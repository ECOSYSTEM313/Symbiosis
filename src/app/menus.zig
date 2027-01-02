//! The menus. The window makes them from this list, and the finder looks through it.
const std = @import("std");
const Ui = @import("ui.zig");
const Cards = @import("help_cards.zig");

/// What only concerns the windows themselves.
pub const Window = enum { project_window, mixer, stage, fm1, consoles, emerald, move, recover_all, save1, save2, save3, recall1, recall2, recall3, touch_grid, quick_mix, rack };
// With a command key, and Shift, Option or Control if it says so.
pub const shift = 1 << 17;
pub const control = 1 << 18;
pub const option = 1 << 19;
pub const command = 1 << 20;
/// One without a title is a line between the others. Exactly one of the last four says
/// what it does; `action` is a method of the application or the window.
pub const Item = struct {
    title: ?[:0]const u8,
    key: [:0]const u8 = "",
    with: usize = 0,
    /// What else somebody may call it who looks for it.
    also: []const u8 = "",
    what: ?Ui.Command = null,
    window: ?Window = null,
    card: ?Cards.Card = null,
    action: ?[:0]const u8 = null,
};
pub const cards = blk: {
    var list: [Cards.all.len]Item = undefined;
    for (Cards.all, &list) |card, *item| {
        item.* = .{ .title = card.title(), .card = card, .also = card.aliases() };
    }
    break :blk list;
};
pub const Menu = struct { title: [:0]const u8, items: []const Item };
pub const consoles_window = Item{ .title = "Studio Consoles", .window = .consoles, .key = "i", .with = option, .also = "WING Rack Behringer Tascam Model 24 multitrack USB patch remote OSC" };
pub const mixer_window = Item{ .title = "Mixer Window", .window = .mixer, .key = "5", .with = option, .also = "faders second console inserts preamp channel EQ" };
pub const rack_window = Item{ .title = "Rack Window", .window = .rack, .key = "r", .with = control, .also = "second screen patch modular cables detached devices" };
pub const touch_grid = Item{ .title = "Touch Grid", .window = .touch_grid, .key = "g", .with = control, .also = "monome touchscreen live performance clip launcher pads scenes" };
pub const quick_mix = Item{ .title = "Quick Mix", .window = .quick_mix, .key = "m", .with = control, .also = "condensed touchscreen live performance mixer sends volume faders" };
pub const groovebox_export = Item{ .title = "Export Drums to a Groovebox…", .action = "exportGroovebox:", .also = "behringer kick kickPrj standalone pads samples project" };
const line: Item = .{ .title = null };
pub const all = [_]Menu{
    .{ .title = "Symbiosis", .items = &.{
        .{ .title = "About Symbiosis", .action = "orderFrontStandardAboutPanel:" },
        line,
        .{ .title = "Settings…", .key = ",", .what = .preferences, .also = "preferences options audio interface buffer midi folders" },
        line,
        .{ .title = "Hide Symbiosis", .action = "hide:", .key = "h" },
        .{ .title = "Hide Others", .action = "hideOtherApplications:", .key = "h", .with = option },
        .{ .title = "Show All", .action = "unhideAllApplications:" },
        line,
        .{ .title = "Quit Symbiosis", .action = "quit:", .key = "q" },
    } },
    .{ .title = "File", .items = &.{
        .{ .title = "New", .action = "newProject:", .key = "n", .also = "project song" },
        .{ .title = "Open…", .action = "openProject:", .key = "o", .also = "project song load" },
        .{ .title = "Open without Plug-ins…", .action = "openAsleep:", .also = "safe recovery crash offline" },
        line,
        .{ .title = "Save", .action = "saveProject:", .key = "s", .also = "project song" },
        .{ .title = "Save As…", .action = "saveProjectAs:", .key = "s", .with = shift },
        .{ .title = "Keep a Version…", .key = "s", .with = option, .what = .keep_version, .also = "snapshot backup" },
        .{ .title = "Collect Sounds", .action = "collectSounds:", .also = "samples files all consolidate" },
        .{ .title = "Collect All and Save…", .action = "collectAll:", .also = "pack one file backup archive whole song sounds versions send" },
        .{ .title = "Find Missing Sounds…", .what = .find_sounds, .also = "samples relink lost files media" },
        .{ .title = "Wake All Plug-ins", .what = .wake, .also = "online start vst au clap" },
        line,
        .{ .title = "Export Audio…", .key = "r", .with = shift, .what = .bounce, .also = "bounce render mixdown wav stems" },
        line,
        .{ .title = "Import DAWproject…", .action = "importDAWproject:", .also = "exchange bitwig cubase studio one" },
        .{ .title = "Export DAWproject…", .action = "exportDAWproject:", .also = "exchange bitwig cubase studio one" },
        groovebox_export,
        line,
        .{ .title = "Open Notes from MIDI or MusicXML…", .what = .open_notes, .also = "import score sheet mid" },
        .{ .title = "Save Notes as MusicXML", .what = .save_xml, .also = "export score sheet" },
        .{ .title = "Save Notes as MIDI", .what = .save_midi, .also = "export mid" },
    } },
    .{ .title = "Edit", .items = &.{
        .{ .title = "Undo", .key = "z", .what = .undo },
        .{ .title = "Redo", .key = "z", .with = shift, .what = .redo },
        .{ .title = "Undo Steps", .key = "z", .with = option, .what = .steps, .also = "history" },
        line,
        .{ .title = "Cut", .key = "x", .what = .cut },
        .{ .title = "Copy", .key = "c", .what = .copy },
        .{ .title = "Paste", .key = "v", .what = .paste },
        .{ .title = "Duplicate", .key = "d", .what = .duplicate },
        .{ .title = "Delete", .what = .delete },
        .{ .title = "Select All", .key = "a", .what = .all },
        line,
        .{ .title = "Split", .key = "e", .what = .split, .also = "cut clip razor" },
        .{ .title = "Join", .what = .join, .also = "heal rejoin merge glue cut clip" },
        .{ .title = "Loop This Part", .key = "l", .what = .loop_it, .also = "cycle" },
        line,
        .{ .title = "Rename", .key = "r", .what = .rename },
        .{ .title = "Type Words on the Notes", .what = .words, .also = "lyrics syllables" },
        .{ .title = "Search the Browser", .key = "f", .what = .search, .also = "find sounds devices" },
        .{ .title = "Find a Command…", .key = "p", .what = .finder },
    } },
    .{ .title = "Create", .items = &.{
        .{ .title = "MIDI Track", .key = "t", .with = shift, .what = .midi_track, .also = "new add instrument" },
        .{ .title = "Audio Track", .key = "t", .what = .audio_track, .also = "new add" },
        .{ .title = "Return Track", .key = "t", .with = option, .what = .return_track, .also = "new add send bus aux" },
        line,
        .{ .title = "Group Tracks", .key = "g", .what = .group, .also = "folder bus" },
        .{ .title = "Ungroup Tracks", .key = "g", .with = shift, .what = .ungroup },
        .{ .title = "Freeze or Unfreeze Track", .key = "f", .with = shift, .what = .freeze, .also = "cpu render" },
        .{ .title = "Turn Track into Sound", .key = "f", .with = option, .what = .commit, .also = "commit flatten bounce in place" },
        line,
        .{ .title = "Clip", .key = "m", .with = shift, .what = .new_clip, .also = "new add empty" },
        line,
        .{ .title = "Scene onto the Timeline", .key = "j", .what = .add_scene, .also = "arrangement" },
        .{ .title = "Mark on the Timeline", .key = "j", .with = shift, .what = .add_mark, .also = "marker locator cue" },
        .{ .title = "Tempo on the Timeline", .key = "j", .with = option, .what = .add_tempo, .also = "bpm speed" },
        .{ .title = "Write a Performance", .key = "r", .with = option, .what = .write, .also = "record arrangement" },
        line,
        .{ .title = "Record Takes of a Sound", .key = "e", .with = shift, .what = .takes, .also = "comping lanes" },
        .{ .title = "Flatten the Takes", .key = "e", .with = option, .what = .flatten, .also = "comp" },
        line,
        .{ .title = "Normalize Clip", .what = .normalize, .also = "gain peak loud level volume" },
        .{ .title = "Pin a Sound to the Grid", .key = "u", .what = .pin, .also = "warp markers" },
        .{ .title = "Take Its Pins Away", .key = "u", .with = shift, .what = .unpin, .also = "warp markers" },
        line,
        .{ .title = "Take Apart into Voice, Drums, Bass and Rest", .key = "a", .with = option, .what = .apart, .also = "stems separation split vocals" },
        .{ .title = "Duplicate as Linked Clip", .what = .link_clip, .also = "copy shared alias ghost" },
        .{ .title = "Unlink Clip", .what = .unlink_clip, .also = "linked alias independent" },
        .{ .title = "Automatic Crossfades", .what = .auto_fade, .also = "fades timeline audio clips edges clicks" },
        .{ .title = "Mix or Reference (A/B)", .key = "b", .what = .versus, .also = "compare reference track ab switch" },
        .{ .title = "Take Apart into Voice and Rest", .key = "a", .with = control, .what = .apart_voice, .also = "stems separation split vocals karaoke" },
        .{ .title = "Larger Text", .what = .larger_text, .also = "bigger size zoom accessibility vision 125 150" },
        .{ .title = "Network for Watershed…", .what = .network, .also = "stems separation model" },
    } },
    .{ .title = "View", .items = &.{
        .{ .title = "Clip Editor", .key = "1", .with = option, .what = .clip_view, .also = "clip view expand focused" },
        .{ .title = "Session View", .key = "2", .with = option, .what = .session_view, .also = "grid clips" },
        .{ .title = "DJ View", .key = "3", .with = option, .what = .dj_view, .also = "decks mix" },
        .{ .title = "Studio View", .key = "4", .with = option, .what = .studio_view },
        .{ .title = "Controls View", .key = "8", .with = option, .what = .controls_view, .also = "touch macro fader sequencer bubble" },
        .{ .title = "Look and Skins…", .key = "k", .with = option, .what = .look, .also = "theme color dark light pastel contrast knobs appearance skin" },
        .{ .title = "Lock or Unlock View", .key = "l", .with = option, .what = .view_lock, .also = "show live" },
        line,
        .{ .title = "Grid or Timeline", .key = "1", .what = .page, .also = "desktop arrangement" },
        .{ .title = "Rack", .key = "6", .what = .rack, .also = "modular modules cables patch" },
        .{ .title = "Lab", .key = "7", .what = .lab, .also = "protein code build device" },
        .{ .title = "Clip or Devices", .key = "2", .what = .tab, .also = "detail lower" },
        .{ .title = "Groovebox", .what = .groovebox, .also = "drums pads box sampler kick steps mpc" },
        .{ .title = "Automation", .key = "4", .what = .automation, .also = "envelopes lanes modulation" },
        .{ .title = "Score", .key = "8", .what = .score, .also = "sheet music notation staff" },
        .{ .title = "Chords", .key = "9", .what = .chords, .also = "harmony key" },
        .{ .title = "Tuning", .key = "9", .with = shift, .what = .tuning, .also = "microtonal scale scala temperament just intonation cents pitch 432 mts-esp" },
        .{ .title = "Lyrics", .key = "0", .what = .lyrics, .also = "words text" },
        .{ .title = "Set List and Stage", .key = "0", .with = option, .what = .set_list, .also = "show live songs concert" },
        .{ .title = "Stage with the Words", .key = "0", .with = shift, .what = .stage, .also = "lyrics teleprompter" },
        .{ .title = "Resume Automation", .key = "a", .with = shift, .what = .regain, .also = "re-enable" },
        .{ .title = "Back to the Timeline", .key = "b", .with = shift, .what = .to_timeline, .also = "arrangement" },
        .{ .title = "Fold a Group or Show Its Tracks", .what = .fold },
        line,
        .{ .title = "Next Segment of the Loop", .key = "]", .what = .next_segment },
        .{ .title = "Segment Before It", .key = "[", .what = .last_segment },
        line,
        .{ .title = "Browser", .key = "b", .with = option, .what = .browser, .also = "folders left side" },
        .{ .title = "Lower Part", .key = "l", .with = shift | option, .what = .detail, .also = "detail view hide" },
        line,
        .{ .title = "Metronome", .key = "k", .with = shift, .what = .click, .also = "click" },
        .{ .title = "Computer Keys Play Notes", .key = "k", .what = .keyboard, .also = "keyboard typing" },
        .{ .title = "MIDI Map", .key = "m", .what = .map, .also = "learn controller mapping" },
        .{ .title = "Mappings", .what = .mappings, .also = "controller hardware profiles by company manufacturer" },
        .{ .title = "MIDI Devices", .key = "3", .what = .midi, .also = "inputs outputs ports sync" },
        .{ .title = "Follow a MIDI Clock", .what = .follow, .also = "sync external slave" },
        line,
        .{ .title = "Versions", .key = "5", .what = .versions, .also = "history backup snapshots" },
        line,
        .{ .title = "Full Screen", .action = "toggleFullScreen:", .key = "f", .with = control },
    } },
    .{ .title = "Window", .items = &.{
        .{ .title = "Main Window", .window = .project_window, .key = "7", .with = option },
        touch_grid,
        quick_mix,
        mixer_window,
        rack_window,
        consoles_window,
        .{ .title = "FM-1 Studio", .window = .fm1, .key = "9", .with = option, .also = "pocket synthesizer panel development hardware" },
        .{ .title = "Emerald", .window = .emerald, .key = "y", .with = option, .also = "sound analyser analyzer spectrum spectrogram scope oscilloscope waveform correlation phase frequency" },
        .{ .title = "Stage Display", .window = .stage, .key = "6", .with = option, .also = "second screen performer" },
        line,
        .{ .title = "Move to Next Display", .window = .move },
        .{ .title = "Bring All Windows Back", .window = .recover_all },
        line,
        .{ .title = "Save Window Layout 1", .window = .save1 },
        .{ .title = "Save Window Layout 2", .window = .save2 },
        .{ .title = "Save Window Layout 3", .window = .save3 },
        .{ .title = "Recall Window Layout 1", .window = .recall1, .key = "1", .with = control },
        .{ .title = "Recall Window Layout 2", .window = .recall2, .key = "2", .with = control },
        .{ .title = "Recall Window Layout 3", .window = .recall3, .key = "3", .with = control },
        line,
        .{ .title = "Close", .action = "performClose:", .key = "w" },
        .{ .title = "Minimize", .action = "performMiniaturize:" },
        .{ .title = "Zoom", .action = "performZoom:" },
    } },
    .{ .title = "Help", .items = &cards },
};
/// The keys of an item in words, since the letters of the window have no signs for them.
pub fn keys(i: *const Item, buf: *[40]u8) []const u8 {
    if (i.key.len == 0) return "";
    var w = std.Io.Writer.fixed(buf);
    for ([_]usize{ control, option, shift }, [_][]const u8{ "Ctrl ", "Opt ", "Shift " }) |bit, name| if (i.with & bit != 0) w.writeAll(name) catch {};
    w.print("Cmd {c}", .{std.ascii.toUpper(i.key[0])}) catch {};
    return w.buffered();
}

test "every line of the menus does one thing, and no two have the same keys" {
    var buf: [40]u8 = undefined;
    var other: [40]u8 = undefined;
    for (all, 0..) |m, a| for (m.items, 0..) |*i, b| {
        const n = @as(usize, @intFromBool(i.what != null)) + @intFromBool(i.window != null) + @intFromBool(i.card != null) + @intFromBool(i.action != null);
        try std.testing.expectEqual(@as(usize, if (i.title == null) 0 else 1), n);
        if (i.key.len == 0) continue;
        for (all, 0..) |z, c| for (z.items, 0..) |*j, d| if (a != c or b != d) {
            if (std.mem.eql(u8, keys(i, &buf), keys(j, &other))) {
                std.debug.print("{s} and {s} are both {s}\n", .{ i.title.?, j.title.?, keys(i, &buf) });
                return error.SameKeys;
            }
        };
    };
    try std.testing.expectEqualStrings("Opt Cmd Z", keys(&.{ .title = "", .key = "z", .with = option }, &buf));
}
