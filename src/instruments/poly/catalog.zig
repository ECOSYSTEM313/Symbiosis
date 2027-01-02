//! Standalone keyboard inventory shared by search, rack and instrument views.
const Module = @import("../../rack/module.zig");
const Text = []const u8;
pub const Card = struct { voices: Text, osc: Text, roles: Text, notes: Text, accent: u32, category: Text = "Poly Synth" };
fn synth(voices: Text, osc: Text, roles: Text, notes: Text, accent: u32) Card {
    return .{ .voices = voices, .osc = osc, .roles = roles, .notes = notes, .accent = accent };
}
pub fn get(k: Module.Kind) ?Card {
    return switch (k) {
        .keys => synth("16", "Strings / tine / reed / FM / VA", "Piano / Electric / Keys / Pad", "Hammer, pickup and damper controls, FM pairs and seven filter colors.", 0x87ddcb),
        .mallet => synth("16", "Impact + noise / two bodies", "Mallet / Percussion / Keys", "Strike two resonators together or feed the first body into the second.", 0xf2bc75),
        .helix_f8 => synth("16", "8 operators / 32 FM graphs", "Keys / Pad / Lead / Arp / Bass", "Morph two FM graphs, patch operators or select six-op log mode.", 0xaef588),
        .artemis => synth("16", "8 digital oscillators / 4 pairs", "Keys / Pad / Lead / Arp / Bass", "Phase-warped cosine ROM, a tapped DAC and four-pole analog color.", 0xa9c4ff),
        .octavia => synth("16", "Twin VCO / hard sync", "Pad / Lead / Arp / Bass", "Stepped four-pole resonance, dual state filters and a limited ladder.", 0xff856f),
        .traveler => synth("8", "DCO pair + divide-down", "Strings / Pad / Lead / Bass / Arp", "Shared octave clocks feed the orchestra beside two routed filters.", 0xffb15e),
        .leto => synth("8", "Dual analog + ring", "Pad / Lead / Arp / Bass", "Pressure sweeps ladder, OTA or chip filtering before ensemble.", 0xffcd83),
        .ceres => synth("8", "DCO + VCO", "Pad / Lead / Arp / Bass", "Clocked contours drive parallel diode and OTA filter paths.", 0x9dffdb),
        .ion_p8 => synth("8", "Four dual oscillator cards", "Brass / Pad / Lead", "Independent phases and component offsets give each slot its color.", 0xffb879),
        .wave16 => synth("16", "Spectral wavetable", "Pad / Lead / Bass", "Spectral cycles interpolate as tables morph across the keyboard.", 0x78dcff),
        .mega_parsec => synth("8", "Eight hybrid slots", "Pad / Pluck / Lead", "Oscillators excite delay strings and banks of modal resonators.", 0xe9be6d),
        .nimbus => synth("8", "Four-corner vector", "Pad / Ambient", "Moving vector coordinates blend four sources during a held note.", 0xc7a6ff),
        .cl1_morph => synth("6", "Neural spectral hybrid", "Pad / Lead / Texture", "Scene morphing joins analog, wavetable, FM and physical strings.", 0xb1f291),
        .reef => synth("All keys", "Divide-down", "Organ / Strings / Pad", "Shared dividers lock related octaves while keys articulate separately.", 0x8de4c9),
        .grain => synth("All keys", "Granular sample cloud", "Pad / Texture / Rhythm", "Grain windows overlap while position, spray and pitch move.", 0xf4aca0),
        .wolf16 => .{ .category = "Sampler", .voices = "8", .osc = "Variable-depth PCM", .roles = "Keys / Drums / Lo-fi", .notes = "Capture clock and quantization reshape each sample before playback.", .accent = 0xff967c },
        .sample_keys => .{ .category = "Sampler", .voices = "16", .osc = "Mapped samples", .roles = "Keys / Pad / Bass", .notes = "Root tuning and loop points map sampled regions across the keys.", .accent = 0x93ceff },
        .pigeon => .{ .category = "External MIDI", .voices = "Hardware", .osc = "Connected instrument", .roles = "MIDI / Audio return", .notes = "MIDI goes out and the return path compensates for hardware delay.", .accent = 0xc6cedd },
        .fm1_pocket => synth("8", "Acid oscillator", "Bass / Lead", "Accent and slide shape a driven resonant filter sweep.", 0xe9f175),
        .fm1_analog => synth("8", "Detuned analog pair", "Pad / Lead / Bass", "Blend detuned waves with noise before resonance and drive.", 0xfbbd74),
        .fm1_lofi => synth("8", "Chip waveform", "Arp / Lead / Lo-fi", "Duty cycle and pitch sweep shape the source before crushing.", 0xf598b8),
        .fm1_noise => synth("8", "Colored noise", "Texture / Percussion", "Key tracking tunes resonance while density and drift animate noise.", 0xb6dcff),
        .fm1_phase => synth("8", "Phase distortion", "Keys / Pad / Bass", "An envelope changes wave distortion before sub and fold stages.", 0xa696ff),
        .fm1_trio => synth("8", "Three oscillators", "Chord / Lead / Pad", "Two intervals build a chord above the root with detune and width.", 0xff9980),
        .fm1_wheel => synth("8", "Tonewheel registers", "Organ / Keys", "Registers, key click and percussion feed drive and rotor motion.", 0xe6b87f),
        else => null,
    };
}

// Voice count and role come from the actual factory patch.
pub const Design = struct { Text, Text };
pub fn design(k: @import("../../app/voice.zig").Ready) ?Design {
    return switch (k) {
        .andromeda => .{ "Four-source vector", "A vector mixer blends three VCO designs and a DCO into a four-pole filter." },
        .ant_colony => .{ "Chameleon", "A beehive modulator and two contours animate a Dragonfly filter." },
        .banyan => .{ "Dual ramp VCO", "Two modulation paths and three contours shape the oscillator pair." },
        .bluebell => .{ "Twin Driftwood", "Two physical voices converge at a shared summing stage." },
        .miranda => .{ "Twin discrete VCO", "Ring modulation adds sidebands before the four-pole filter." },
        .nereid => .{ "Discrete VCO", "A slow modulation source drives motion through a ladder filter." },
        .condor => .{ "Four discrete VCOs", "Two pairs have their own multimode filters and amplitude contours." },
        .delphi => .{ "Dual ramp VCO", "Oscillator cross-modulation and two contours feed a four-pole filter." },
        .drift_v8 => .{ "DCO + ramp VCO", "Two independent OTA filters meet at a stereo mixer." },
        .europa => .{ "Twin discrete VCO", "Two multimode filters feed a vector mixer for moving stereo color." },
        .firefly => .{ "Dual wavetable", "Digital wave sources meet an analog-style four-pole filter." },
        .fjord => .{ "Dual ramp VCO", "Ring modulation meets multimode and four-pole filtering." },
        .four_winds => .{ "Four wavetables", "A vector path moves between four wave sources as the note sustains." },
        .helix => .{ "Triple VCO", "Two envelope designs and a ladder filter shape the oscillator stack." },
        .hornbill => .{ "Twin discrete VCO", "Cross-modulation feeds high-pass and low-pass stages in series." },
        .ivory_gull => .{ "Gossamer + Driftwood", "Two physical models share a summing bus and amplitude envelope." },
        .kelp_forest => .{ "Lyrebird", "Random modulation and a low-pass gate soften the attack." },
        .kepler_16b => .{ "Twin integrated voices", "A vector mixer blends two integrated synth voices." },
        .lantern => .{ "Twin additive banks", "Separate gain stages let the partial banks evolve independently." },
        .loon => .{ "Twin Bulrush", "Two modeled reed voices meet at a common bus and amplifier." },
        .luna_moth => .{ "Dual Chameleon", "Switched modulation and a multimode filter shape the two sources." },
        .marsh_frogs => .{ "Lyrebird", "Burst gates and a four-phase LFO animate the paired filter." },
        .monsoon => .{ "Twin DCO", "Ring modulation adds sum and difference tones to the DCO pair." },
        .neptune => .{ "Discrete + saw VCO", "Independent contours shape a multimode and four-pole filter pair." },
        .nightjar => .{ "Twin Gossamer", "Two string models share a final amplifier and level contour." },
        .oberon => .{ "Discrete VCO", "Paired pole filters and two types of gain cell shape a single source." },
        .redwood => .{ "Twin discrete VCO", "A multimode filter blends responses under envelope control." },
        .saturn => .{ "DCO + ramp VCO", "Two low-pass paths combine clocked and free-running oscillators." },
        .stork => .{ "Twin DCO", "Two digitally timed oscillators feed a resonant four-pole filter." },
        .thunderhead => .{ "Three ramp VCOs", "Dual modulation paths and a ladder filter shape the VCO stack." },
        .tidepool => .{ "Two DCOs + VCO", "Three envelopes articulate the organ, string and synth layers." },
        .trumpeter => .{ "Twin Bulrush", "Two reed models feed a common bus with an amplitude contour." },
        .umbriel => .{ "Gas discharge", "Paired bridge filters color a four-voice gas oscillator model." },
        .vega => .{ "Twin VCO", "A ring modulator and two gain stages feed the ladder voice." },
        .hyperion => .{ "Triple VCO", "Two envelopes and a ladder filter shape three oscillator registers." },
        .rigel => .{ "Triple VCO", "Two gain paths articulate the attack and body of each tine." },
        else => null,
    };
}
