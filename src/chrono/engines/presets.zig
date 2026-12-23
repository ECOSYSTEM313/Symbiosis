const h = @import("harmony/catalog.zig");
const m = @import("melody/catalog.zig");
const me = @import("melody/engine.zig");
const b = @import("bass/bass_patterns.zig");
const r = @import("rhythm/catalog.zig");
const o = @import("polyphony/orchestration.zig");
const oc = @import("polyphony/catalog.zig");
const nav = @import("navigation.zig");
pub const Settings = struct {
    navigation: nav.Navigation = .{},
    progression: h.ProgressionId = .dark_techno,
    // Optional substitute scale. Formula-based progressions are validated with strict policy.
    scale_override: ?h.ScaleId = null,
    strict_scale: bool = true,
    melody: me.Pattern = m.pendulum,
    melody_transform: me.Transform = .prime,
    melody_rhythm: r.PatternId = .acid_trigger,
    bass: b.PatternId = .techno_syncopated,
    drum_kit: usize = 0,
    seed: u64 = 313,
    bpm: u16 = 132,
    // bass, harmony, melody, answer, drums
    instruments: [5]oc.InstrumentId = .{ .synth_bass1, .warm_pad, .square_lead, .saw_lead, .orchestral_drums },
    motif_index: usize = 15,
    answer_enabled: bool = true,
    drums_enabled: bool = true,
    // explicit fallback for chord-root/pedal contexts outside parent-scale bridge
    root_bass_fallback: bool = false,
    // form only affects arranged output, not the base phrase
    sections: []const o.Section = &.{ .{ .active_mask = 0x11 }, .{ .active_mask = 0x17 }, .{ .active_mask = 0x1f, .repeats = 2 }, .{ .active_mask = 0x06 }, .{ .active_mask = 0x1f, .repeats = 2 } },
};
pub const Preset = enum { dark_techno, detroit, deep_house, acid, trance, synthwave, baroque, ambient, modal, cinematic };
pub fn get(id: Preset) Settings {
    var c: Settings = .{};
    switch (id) {
        .dark_techno => {},
        .detroit => {
            c.progression = .detroit_modal;
            c.strict_scale = false;
            c.root_bass_fallback = true;
            c.drum_kit = 1;
            c.bpm = 128;
            c.melody = m.broken_thirds_alt;
        },
        .deep_house => {
            c.progression = .deep_house;
            c.drum_kit = 11;
            c.bpm = 122;
            c.bass = .disco_offbeat;
            c.melody = m.thirds_chain;
            c.strict_scale = false;
            c.root_bass_fallback = true;
        },
        .acid => {
            c.progression = .acid_pedal;
            c.bass = .techno_three_cell;
            c.drum_kit = 6;
            c.melody_rhythm = .acid_ratchet;
            c.bpm = 140;
            c.strict_scale = false;
            c.root_bass_fallback = true;
        },
        .trance => {
            c.progression = .trance_minor;
            c.bass = .offbeat_darkwave;
            c.drum_kit = 8;
            c.melody = m.broken_thirds;
            c.melody_rhythm = .trance_bass;
            c.bpm = 138;
        },
        .synthwave => {
            c.progression = .synthwave_dark;
            c.strict_scale = false;
            c.root_bass_fallback = true;
            c.drum_kit = 13;
            c.bass = .italo_octave;
            c.melody = m.scalar_peak;
            c.bpm = 104;
        },
        .baroque => {
            c.progression = .pachelbel;
            c.bass = .alberti_bass;
            c.melody = m.broken_thirds;
            c.melody_rhythm = .allemande;
            c.drums_enabled = false;
            c.bpm = 94;
            c.instruments = .{ .cello, .harpsichord, .violin, .flute, .orchestral_drums };
            c.motif_index = 0;
            c.sections = &.{.{ .active_mask = 15, .repeats = 2 }};
        },
        .ambient => {
            c.progression = .ambient_lydian;
            c.strict_scale = false;
            c.root_bass_fallback = true;
            c.drums_enabled = false;
            c.bass = .rock_eighths;
            c.melody = m.scalar_3;
            c.melody_rhythm = .waltz_34;
            c.bpm = 76;
            c.instruments = .{ .synth_bass2, .warm_pad, .celesta, .choir_pad, .orchestral_drums };
            c.sections = &.{ .{ .active_mask = 2 }, .{ .active_mask = 6 }, .{ .active_mask = 15 } };
        },
        .modal => {
            c.progression = .dorian_i_iv;
            c.bass = .root_fifth;
            c.melody = m.pendulum;
            c.bpm = 110;
            c.drum_kit = 3;
        },
        .cinematic => {
            c.progression = .trance_minor;
            c.drums_enabled = false;
            c.bass = .rock_eighths;
            c.melody = m.leap_step;
            c.melody_rhythm = .gavotte;
            c.bpm = 88;
            c.instruments = .{ .contrabass, .string_ensemble, .violin, .french_horn, .orchestral_drums };
            c.sections = &.{ .{ .active_mask = 3 }, .{ .active_mask = 7 }, .{ .active_mask = 15 } };
        },
    }
    return c;
}
