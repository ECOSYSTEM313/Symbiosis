const e = @import("engine.zig");
pub const Pattern = e.Pattern;

pub const scalar_2: Pattern = .{ .id = "scalar_2", .name = "Two-note run", .category = .scalar, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1 }, .description = "Adjacent rising pair" };
pub const scalar_3: Pattern = .{ .id = "scalar_3", .name = "Three-note run", .category = .scalar, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 2 }, .description = "Overlapping triplet cell" };
pub const scalar_4: Pattern = .{ .id = "scalar_4", .name = "Four-note run", .category = .scalar, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 3 }, .description = "Continuous rolling scalar motion" };
pub const scalar_5: Pattern = .{ .id = "scalar_5", .name = "Five-note run", .category = .scalar, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 3, 4 }, .description = "Asymmetric grouping" };
pub const scalar_6: Pattern = .{ .id = "scalar_6", .name = "Six-note run", .category = .scalar, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 3, 4, 5 }, .description = "Sextuplet contour" };
pub const scalar_7: Pattern = .{ .id = "scalar_7", .name = "Seven-note run", .category = .scalar, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 3, 4, 5, 6 }, .description = "Seven-event scalar phrase" };
pub const scalar_8: Pattern = .{ .id = "scalar_8", .name = "Eight-note run", .category = .scalar, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 3, 4, 5, 6, 7 }, .description = "Eight events, not necessarily an octave" };
pub const triplet_overlap: Pattern = .{ .id = "triplet_overlap", .name = "Overlapping triplets", .category = .scalar, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 1, 2 }, .description = "Two-degree sequence advance" };
pub const tetrachord_blocks: Pattern = .{ .id = "tetrachord_blocks", .name = "Four-note blocks", .category = .scalar, .space = .scale, .sequence_step = 4, .offsets = &.{ 0, 1, 2, 3 }, .description = "Non-overlapping groups" };
pub const sawtooth: Pattern = .{ .id = "sawtooth", .name = "Sawtooth", .category = .scalar, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 1 }, .description = "Step-back scalar run" };
pub const double_saw: Pattern = .{ .id = "double_saw", .name = "Double sawtooth", .category = .scalar, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 1, 2, 1, 2, 3, 4, 3 }, .description = "Two interlocking waves" };
pub const pendulum: Pattern = .{ .id = "pendulum", .name = "Pendulum scale", .category = .scalar, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 2, 1, 3, 2, 4 }, .description = "Alternating leap-and-step" };
pub const rolling_wave: Pattern = .{ .id = "rolling_wave", .name = "Rolling wave", .category = .scalar, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 1, 2, 3, 2, 1 }, .description = "Six-note arch" };
pub const scalar_peak: Pattern = .{ .id = "scalar_peak", .name = "Peak-and-return", .category = .scalar, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 3, 4, 3, 2, 1 }, .description = "Eight-event arch" };
pub const backtrack: Pattern = .{ .id = "backtrack", .name = "Backtracking run", .category = .scalar, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 1, 2, 1, 0, 1, 2, 3 }, .description = "Retrace before continuing" };
pub const stutter_run: Pattern = .{ .id = "stutter_run", .name = "Repeated-note run", .category = .scalar, .space = .scale, .sequence_step = 3, .offsets = &.{ 0, 0, 1, 1, 2, 2 }, .description = "Rearticulated scalar degrees" };
pub const echo_run: Pattern = .{ .id = "echo_run", .name = "Scalar echo", .category = .scalar, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 1, 2, 0, 1, 2 }, .description = "Cell repeated before transposition" };
pub const skip_restart: Pattern = .{ .id = "skip_restart", .name = "Skip and restart", .category = .scalar, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 1, 3, 1, 2, 4 }, .description = "Interleaved disjunct scalar fragments" };
pub const step_anticipation: Pattern = .{ .id = "step_anticipation", .name = "One-step anticipation", .category = .scalar, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 2, 1, 2 }, .description = "Preview next target" };
pub const descending_pickup: Pattern = .{ .id = "descending_pickup", .name = "Descending pickup", .category = .scalar, .space = .scale, .sequence_step = 1, .offsets = &.{ -2, -1, 0, 1 }, .description = "Approach anchor from below" };
pub const broken_thirds: Pattern = .{ .id = "broken_thirds", .name = "Broken thirds", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 2 }, .description = "Root and two-degree skip" };
pub const broken_thirds_alt: Pattern = .{ .id = "broken_thirds_alt", .name = "Alternating thirds", .category = .intervals, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 2, 3, 1 }, .description = "Alternate ascending and descending skips" };
pub const broken_fourths: Pattern = .{ .id = "broken_fourths", .name = "Broken fourths", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 3 }, .description = "Three-degree skip" };
pub const broken_fifths: Pattern = .{ .id = "broken_fifths", .name = "Broken fifths", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 4 }, .description = "Four-degree skip" };
pub const broken_sixths: Pattern = .{ .id = "broken_sixths", .name = "Broken sixths", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 5 }, .description = "Five-degree skip" };
pub const broken_sevenths: Pattern = .{ .id = "broken_sevenths", .name = "Broken sevenths", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 6 }, .description = "Six-degree skip" };
pub const broken_octaves: Pattern = .{ .id = "broken_octaves", .name = "Broken octaves", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 0 }, .octaves = &.{ 0, 1 }, .description = "True register octave on every scale" };
pub const alternating_fourths: Pattern = .{ .id = "alternating_fourths", .name = "Alternating fourths", .category = .intervals, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 3, 4, 1 }, .description = "Wide alternating leap" };
pub const alternating_fifths: Pattern = .{ .id = "alternating_fifths", .name = "Alternating fifths", .category = .intervals, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 4, 5, 1 }, .description = "Wide alternating leap" };
pub const alternating_sixths: Pattern = .{ .id = "alternating_sixths", .name = "Alternating sixths", .category = .intervals, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 5, 6, 1 }, .description = "Expansive skip pattern" };
pub const thirds_chain: Pattern = .{ .id = "thirds_chain", .name = "Thirds chain", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 2, 4, 2 }, .description = "Stacked skips and return" };
pub const fourths_chain: Pattern = .{ .id = "fourths_chain", .name = "Fourths chain", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 3, 6, 3 }, .description = "Quartal contour in seven-note scales" };
pub const expanding_leaps: Pattern = .{ .id = "expanding_leaps", .name = "Expanding leaps", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 0, 2, 0, 3, 0, 4 }, .description = "Increasing distance from anchor" };
pub const contracting_leaps: Pattern = .{ .id = "contracting_leaps", .name = "Contracting leaps", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 4, 0, 3, 0, 2, 0, 1 }, .description = "Decreasing distance from anchor" };
pub const contrary_skips: Pattern = .{ .id = "contrary_skips", .name = "Contrary skips", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 2, -1, 3, -2, 4 }, .description = "Expanding mirrored contour" };
pub const leap_step: Pattern = .{ .id = "leap_step", .name = "Leap and step", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 3, 2, 1 }, .description = "Leap then contrary scalar filling" };
pub const leap_rebound: Pattern = .{ .id = "leap_rebound", .name = "Leap and rebound", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 4, 3, 4 }, .description = "Broad leap with upper neighbor" };
pub const octave_rebound: Pattern = .{ .id = "octave_rebound", .name = "Octave rebound", .category = .intervals, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 0, -1, 0 }, .octaves = &.{ 0, 1, 1, 1 }, .description = "Leap and resolve near upper octave" };
pub const triad_up: Pattern = .{ .id = "triad_up", .name = "Triad ascending", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2 }, .min_chord_tones = 3, .description = "Ascending through chord subset" };
pub const triad_wave: Pattern = .{ .id = "triad_wave", .name = "Triad wave", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2, 1 }, .min_chord_tones = 3, .description = "Peak and return" };
pub const triad_permute_021: Pattern = .{ .id = "triad_permute_021", .name = "Triad permutation 021", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 2, 1 }, .min_chord_tones = 3, .description = "Low high middle" };
pub const triad_permute_102: Pattern = .{ .id = "triad_permute_102", .name = "Triad permutation 102", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 1, 0, 2 }, .min_chord_tones = 3, .description = "Middle low high" };
pub const triad_permute_120: Pattern = .{ .id = "triad_permute_120", .name = "Triad permutation 120", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 1, 2, 0 }, .min_chord_tones = 3, .description = "Middle high low" };
pub const triad_permute_201: Pattern = .{ .id = "triad_permute_201", .name = "Triad permutation 201", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 2, 0, 1 }, .min_chord_tones = 3, .description = "High low middle" };
pub const triad_octave: Pattern = .{ .id = "triad_octave", .name = "Triad plus octave", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2, 0 }, .octaves = &.{ 0, 0, 0, 1 }, .min_chord_tones = 3, .description = "True octave completion" };
pub const triad_octave_return: Pattern = .{ .id = "triad_octave_return", .name = "Triad octave return", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2, 0, 2, 1 }, .octaves = &.{ 0, 0, 0, 1, 0, 0 }, .min_chord_tones = 3, .description = "Symmetric chord arch" };
pub const seventh_up: Pattern = .{ .id = "seventh_up", .name = "Seventh chord roll", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2, 3 }, .min_chord_tones = 4, .description = "Four chord tones" };
pub const seventh_wave: Pattern = .{ .id = "seventh_wave", .name = "Seventh chord wave", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2, 3, 2, 1 }, .min_chord_tones = 4, .description = "Four-tone arch" };
pub const seventh_zigzag: Pattern = .{ .id = "seventh_zigzag", .name = "Seventh chord zigzag", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 2, 1, 3 }, .min_chord_tones = 4, .description = "Interlocking chord tones" };
pub const seventh_wide: Pattern = .{ .id = "seventh_wide", .name = "Wide seventh roll", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 2, 1, 3 }, .octaves = &.{ 0, 0, 1, 1 }, .min_chord_tones = 4, .description = "Spread over two registers" };
pub const seventh_pedal: Pattern = .{ .id = "seventh_pedal", .name = "Seventh pedal arpeggio", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 0, 2, 0, 3 }, .min_chord_tones = 4, .description = "Return to bass each time" };
pub const two_octave_roll: Pattern = .{ .id = "two_octave_roll", .name = "Two-octave triad roll", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2, 0, 1, 2, 0 }, .octaves = &.{ 0, 0, 0, 1, 1, 1, 2 }, .min_chord_tones = 3, .description = "Expanding register" };
pub const cross_register: Pattern = .{ .id = "cross_register", .name = "Cross-register triad", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 2, 1, 0, 2, 1 }, .octaves = &.{ 0, 1, 0, 1, 0, 1 }, .min_chord_tones = 3, .description = "Alternating close and wide" };
pub const inside_out: Pattern = .{ .id = "inside_out", .name = "Inside-out roll", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 1, 2, 0, 0 }, .octaves = &.{ 0, 0, 0, 1 }, .min_chord_tones = 3, .description = "Inner chord then outer notes" };
pub const outside_in: Pattern = .{ .id = "outside_in", .name = "Outside-in roll", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 0, 1, 2 }, .octaves = &.{ 0, 1, 0, 0 }, .min_chord_tones = 3, .description = "Outer notes then inner chord" };
pub const sequence_triads: Pattern = .{ .id = "sequence_triads", .name = "Sequential arpeggio", .category = .arpeggio, .space = .chord, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 0 }, .octaves = &.{ 0, 0, 0, 1 }, .min_chord_tones = 3, .description = "Rebuild chord at each scalar root" };
pub const sequence_sevenths: Pattern = .{ .id = "sequence_sevenths", .name = "Sequential seventh roll", .category = .arpeggio, .space = .chord, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 3 }, .min_chord_tones = 4, .description = "Shift chord root each cell" };
pub const prelude_roll: Pattern = .{ .id = "prelude_roll", .name = "Prelude-style roll", .category = .arpeggio, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2, 0, 1, 2, 0, 1 }, .octaves = &.{ 0, 0, 0, 1, 1, 0, 1, 1 }, .min_chord_tones = 3, .description = "Repeated upper chord tones" };
pub const alberti: Pattern = .{ .id = "alberti", .name = "Alberti bass", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 2, 1, 2 }, .min_chord_tones = 3, .description = "Low high middle high" };
pub const alberti_alt: Pattern = .{ .id = "alberti_alt", .name = "Alberti alternate", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2, 1 }, .min_chord_tones = 3, .description = "Low middle high middle" };
pub const alberti_extended: Pattern = .{ .id = "alberti_extended", .name = "Extended Alberti", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 2, 0, 2, 1, 2, 0, 2 }, .octaves = &.{ 0, 0, 1, 0, 0, 0, 1, 0 }, .min_chord_tones = 3, .description = "Octave-enhanced accompaniment" };
pub const murky: Pattern = .{ .id = "murky", .name = "Octave bass", .category = .accompaniment, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 0, 0, 0 }, .octaves = &.{ 0, 1, 0, 1 }, .description = "Repeated octave alternation" };
pub const root_fifth: Pattern = .{ .id = "root_fifth", .name = "Root and upper chord tone", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 2, 0, 2 }, .min_chord_tones = 3, .description = "Alternating bass chord tones" };
pub const waltz_roll: Pattern = .{ .id = "waltz_roll", .name = "Waltz-style broken chord", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2 }, .min_chord_tones = 3, .description = "Three attacks, accent first separately" };
pub const waltz_wide: Pattern = .{ .id = "waltz_wide", .name = "Wide waltz roll", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2 }, .octaves = &.{ -1, 0, 0 }, .min_chord_tones = 3, .description = "Lower bass, upper response" };
pub const bass_echo: Pattern = .{ .id = "bass_echo", .name = "Bass and echo", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 0, 1, 2 }, .octaves = &.{ -1, 0, 0, 0 }, .min_chord_tones = 3, .description = "Separated registers" };
pub const rolling_bass: Pattern = .{ .id = "rolling_bass", .name = "Rolling bass", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 2, 0, 1, 2, 1 }, .octaves = &.{ -1, -1, 0, 0, 0, 0 }, .min_chord_tones = 3, .description = "Bass climb into chord" };
pub const broken_waltz: Pattern = .{ .id = "broken_waltz", .name = "Six-event accompaniment", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2, 0, 2, 1 }, .octaves = &.{ -1, 0, 0, -1, 0, 0 }, .min_chord_tones = 3, .description = "Two bass-response groups" };
pub const bass_tenor: Pattern = .{ .id = "bass_tenor", .name = "Bass-tenor exchange", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 0, 2 }, .octaves = &.{ -1, 0, -1, 0 }, .min_chord_tones = 3, .description = "Low pedal with upper response" };
pub const wide_alberti: Pattern = .{ .id = "wide_alberti", .name = "Wide Alberti", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 2, 1, 2 }, .octaves = &.{ -1, 0, 0, 0 }, .min_chord_tones = 3, .description = "Wide bass-to-treble alternation" };
pub const seventh_alberti: Pattern = .{ .id = "seventh_alberti", .name = "Four-tone Alberti variant", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 3, 1, 3, 2, 3 }, .min_chord_tones = 4, .description = "Extended upper pedal" };
pub const broken_chord_echo: Pattern = .{ .id = "broken_chord_echo", .name = "Broken chord echo", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 2, 1, 2, 1 }, .min_chord_tones = 3, .description = "Repeating upper response" };
pub const alternating_registers: Pattern = .{ .id = "alternating_registers", .name = "Alternating registers", .category = .accompaniment, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 0, 1, 1, 2, 2 }, .octaves = &.{ -1, 0, -1, 0, -1, 0 }, .min_chord_tones = 3, .description = "Octave pairs across chord" };
pub const upper_neighbor: Pattern = .{ .id = "upper_neighbor", .name = "Upper neighbor", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 1, 0 }, .description = "Step above target and return" };
pub const lower_neighbor: Pattern = .{ .id = "lower_neighbor", .name = "Lower neighbor", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, -1, 0 }, .description = "Step below target and return" };
pub const turn: Pattern = .{ .id = "turn", .name = "Turn", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 1, 0, -1, 0 }, .description = "Upper target lower target" };
pub const enclosure: Pattern = .{ .id = "enclosure", .name = "Enclosure", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 1, -1, 0 }, .description = "Surround target before resolution" };
pub const cambiata: Pattern = .{ .id = "cambiata", .name = "Cambiata contour", .category = .ornament, .space = .scale, .sequence_step = -1, .offsets = &.{ 0, -1, -3, -2 }, .description = "Step leap step" };
pub const escape: Pattern = .{ .id = "escape", .name = "Escape contour", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 1, -2 }, .description = "Step and opposite leap" };
pub const trill: Pattern = .{ .id = "trill", .name = "Four-event trill", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 1, 0, 1 }, .description = "Repeated neighbors" };
pub const trill_resolve: Pattern = .{ .id = "trill_resolve", .name = "Resolving trill", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 1, 0, 1, 0, -1, 0 }, .description = "Trill ending in lower approach" };
pub const multiple_mordent: Pattern = .{ .id = "multiple_mordent", .name = "Double lower mordent", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, -1, 0, -1, 0 }, .description = "Two lower neighbors" };
pub const appoggiatura: Pattern = .{ .id = "appoggiatura", .name = "Upper approach", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 1, 0 }, .description = "Neighbor resolves to target" };
pub const double_approach: Pattern = .{ .id = "double_approach", .name = "Double approach", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 2, 1, 0 }, .description = "Two steps into target" };
pub const lower_double_approach: Pattern = .{ .id = "lower_double_approach", .name = "Lower double approach", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ -2, -1, 0 }, .description = "Ascending approach" };
pub const neighbor_weave: Pattern = .{ .id = "neighbor_weave", .name = "Neighbor weave", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 1, 0, -1, 0 }, .description = "Alternating ornaments" };
pub const double_enclosure: Pattern = .{ .id = "double_enclosure", .name = "Double enclosure", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 2, -1, 1, -2, 0 }, .description = "Wide surrounding motion" };
pub const delayed_target: Pattern = .{ .id = "delayed_target", .name = "Delayed resolution", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 1, -1, 1, 0 }, .description = "Hold target until end" };
pub const anticipation: Pattern = .{ .id = "anticipation", .name = "Anticipation contour", .category = .ornament, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 0, 1 }, .description = "Repeat next scalar degree" };
pub const grace_pair: Pattern = .{ .id = "grace_pair", .name = "Grace pair", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ -1, 1, 0 }, .description = "Two grace-like degrees" };
pub const suspension_shape: Pattern = .{ .id = "suspension_shape", .name = "Suspension-like contour", .category = .ornament, .space = .scale, .sequence_step = 0, .offsets = &.{ 1, 1, 0 }, .description = "Repeated dissonance then step; rhythm/harmony needed" };
pub const bariolage: Pattern = .{ .id = "bariolage", .name = "Rising pedal alternation", .category = .pedal, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 1, 0, 2, 0, 3, 0, 4 }, .description = "Stable anchor with expanding line" };
pub const pedal_contract: Pattern = .{ .id = "pedal_contract", .name = "Contracting pedal", .category = .pedal, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 4, 0, 3, 0, 2, 0, 1 }, .description = "Converge to anchor" };
pub const pedal_below_above: Pattern = .{ .id = "pedal_below_above", .name = "Two-sided pedal", .category = .pedal, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, -1, 0, 1, 0, -2, 0, 2 }, .description = "Alternate around anchor" };
pub const double_pedal: Pattern = .{ .id = "double_pedal", .name = "Double pedal", .category = .pedal, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 1, 0, 1, 0, 2, 0, 2 }, .description = "Repeat each moving note" };
pub const upper_octave_pedal: Pattern = .{ .id = "upper_octave_pedal", .name = "Upper octave pedal", .category = .pedal, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 1, 0, 2, 0, 3 }, .octaves = &.{ 1, 0, 1, 0, 1, 0 }, .description = "Upper octave anchor" };
pub const low_octave_pedal: Pattern = .{ .id = "low_octave_pedal", .name = "Low octave pedal", .category = .pedal, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 1, 0, 2, 0, 3 }, .octaves = &.{ -1, 0, -1, 0, -1, 0 }, .description = "Lower octave anchor" };
pub const chord_pedal: Pattern = .{ .id = "chord_pedal", .name = "Chord pedal", .category = .pedal, .space = .chord, .sequence_step = 0, .offsets = &.{ 0, 1, 0, 2, 0, 1 }, .min_chord_tones = 3, .description = "Stable root against chord" };
pub const two_register_pedal: Pattern = .{ .id = "two_register_pedal", .name = "Two-register pedal", .category = .pedal, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 1, 0, 2, 0, 3, 0, 4 }, .octaves = &.{ -1, 0, 1, 0, -1, 0, 1, 0 }, .description = "Alternating pedal registers" };
pub const walking_pedal: Pattern = .{ .id = "walking_pedal", .name = "Walking pedal sequence", .category = .pedal, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 2, 0, 3 }, .description = "Anchor shifts between cells" };
pub const pedal_oscillation: Pattern = .{ .id = "pedal_oscillation", .name = "Pedal oscillation", .category = .pedal, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 2, 0, -2, 0, 1, 0, -1 }, .description = "Symmetric alternation" };
pub const leap_fill: Pattern = .{ .id = "leap_fill", .name = "Octave leap and fill", .category = .virtuoso, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 0, -1, -2, -3 }, .octaves = &.{ 0, 1, 1, 1, 1 }, .description = "Octave leap then three descending steps" };
pub const octave_fan: Pattern = .{ .id = "octave_fan", .name = "Octave fan", .category = .virtuoso, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 0, 2, 0, 3 }, .octaves = &.{ 0, 1, 0, 1, 0, 1 }, .description = "Wide expansion" };
pub const octave_tetrachord: Pattern = .{ .id = "octave_tetrachord", .name = "Octave-switching tetrachord", .category = .virtuoso, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 3 }, .octaves = &.{ 0, 1, 0, 1 }, .description = "Alternate registers" };
pub const octave_pairs: Pattern = .{ .id = "octave_pairs", .name = "Octave pairs", .category = .virtuoso, .space = .scale, .sequence_step = 3, .offsets = &.{ 0, 0, 1, 1, 2, 2 }, .octaves = &.{ 0, 1, 0, 1, 0, 1 }, .description = "Three rising octave pairs" };
pub const octave_arch: Pattern = .{ .id = "octave_arch", .name = "Octave arch", .category = .virtuoso, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 0, 2, 1 }, .octaves = &.{ 0, 0, 0, 1, 0, 0 }, .description = "Peak at octave" };
pub const cross_hands: Pattern = .{ .id = "cross_hands", .name = "Cross-register sweep", .category = .virtuoso, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 2, 1, 3, 2, 4 }, .octaves = &.{ -1, 1, -1, 1, -1, 1 }, .description = "Wide interleaved lines" };
pub const double_arch: Pattern = .{ .id = "double_arch", .name = "Double arch", .category = .virtuoso, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 2, 4, 2, 1, 3, 5, 3 }, .description = "Two overlapping contours" };
pub const spiral: Pattern = .{ .id = "spiral", .name = "Spiral contour", .category = .virtuoso, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, -1, 2, -2, 3, -3, 4 }, .description = "Expanding mirrored intervals" };
pub const leap_approach: Pattern = .{ .id = "leap_approach", .name = "Leap and approach", .category = .virtuoso, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 4, 2, 3, 4 }, .description = "Large jump with approach pattern" };
pub const folded_run: Pattern = .{ .id = "folded_run", .name = "Folded scale run", .category = .virtuoso, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 1, -1, 2, -2, 3 }, .description = "Fold across anchor" };
pub const staggered_octave: Pattern = .{ .id = "staggered_octave", .name = "Staggered octave", .category = .virtuoso, .space = .scale, .sequence_step = 2, .offsets = &.{ 0, 1, 1, 2 }, .octaves = &.{ 0, 1, 0, 1 }, .description = "Interleaving register pairs" };
pub const register_echo: Pattern = .{ .id = "register_echo", .name = "Register echo", .category = .virtuoso, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 0, 1, 2 }, .octaves = &.{ 0, 0, 0, 1, 1, 1 }, .description = "Repeat scalar motif up octave" };
pub const mirror_cell: Pattern = .{ .id = "mirror_cell", .name = "Mirrored cell", .category = .counterpoint, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 2, 0, -1, -2 }, .description = "Alternating prime and inversion fragments" };
pub const contrary_wave: Pattern = .{ .id = "contrary_wave", .name = "Contrary wave", .category = .counterpoint, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, 2, 4, 0, -2, -4 }, .description = "Contrary stacked skips" };
pub const two_voice_interleave: Pattern = .{ .id = "two_voice_interleave", .name = "Interleaved contrary lines", .category = .counterpoint, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 0, 1, -1, 2, -2, 3, -3 }, .description = "One-note-at-a-time contrapuntal contour" };
pub const converging_lines: Pattern = .{ .id = "converging_lines", .name = "Converging lines", .category = .counterpoint, .space = .scale, .sequence_step = 0, .offsets = &.{ -3, 3, -2, 2, -1, 1, 0 }, .description = "Opposed lines converge" };
pub const diverging_lines: Pattern = .{ .id = "diverging_lines", .name = "Diverging lines", .category = .counterpoint, .space = .scale, .sequence_step = 0, .offsets = &.{ 0, -1, 1, -2, 2, -3, 3 }, .description = "Opposed lines diverge" };
pub const imitation_cell: Pattern = .{ .id = "imitation_cell", .name = "Imitative contour", .category = .counterpoint, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 3, 2, 3, 5 }, .description = "Motif followed by two-degree transposition" };
pub const response_cell: Pattern = .{ .id = "response_cell", .name = "Question and response", .category = .counterpoint, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 2, 1, 0, -2, -1 }, .description = "Opposing gestures" };
pub const exchange_cell: Pattern = .{ .id = "exchange_cell", .name = "Register exchange", .category = .counterpoint, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 2, 1, 3 }, .octaves = &.{ 0, 1, 1, 0 }, .description = "Contour exchanges registers" };
pub const retrograde_answer: Pattern = .{ .id = "retrograde_answer", .name = "Retrograde answer", .category = .counterpoint, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 3, 2, 2, 3, 1, 0 }, .description = "Motif followed by reverse" };
pub const inverted_answer: Pattern = .{ .id = "inverted_answer", .name = "Inverted answer", .category = .counterpoint, .space = .scale, .sequence_step = 1, .offsets = &.{ 0, 1, 3, 2, 0, -1, -3, -2 }, .description = "Motif followed by mirror" };

pub const all = [_]Pattern{
    scalar_2,
    scalar_3,
    scalar_4,
    scalar_5,
    scalar_6,
    scalar_7,
    scalar_8,
    triplet_overlap,
    tetrachord_blocks,
    sawtooth,
    double_saw,
    pendulum,
    rolling_wave,
    scalar_peak,
    backtrack,
    stutter_run,
    echo_run,
    skip_restart,
    step_anticipation,
    descending_pickup,
    broken_thirds,
    broken_thirds_alt,
    broken_fourths,
    broken_fifths,
    broken_sixths,
    broken_sevenths,
    broken_octaves,
    alternating_fourths,
    alternating_fifths,
    alternating_sixths,
    thirds_chain,
    fourths_chain,
    expanding_leaps,
    contracting_leaps,
    contrary_skips,
    leap_step,
    leap_rebound,
    octave_rebound,
    triad_up,
    triad_wave,
    triad_permute_021,
    triad_permute_102,
    triad_permute_120,
    triad_permute_201,
    triad_octave,
    triad_octave_return,
    seventh_up,
    seventh_wave,
    seventh_zigzag,
    seventh_wide,
    seventh_pedal,
    two_octave_roll,
    cross_register,
    inside_out,
    outside_in,
    sequence_triads,
    sequence_sevenths,
    prelude_roll,
    alberti,
    alberti_alt,
    alberti_extended,
    murky,
    root_fifth,
    waltz_roll,
    waltz_wide,
    bass_echo,
    rolling_bass,
    broken_waltz,
    bass_tenor,
    wide_alberti,
    seventh_alberti,
    broken_chord_echo,
    alternating_registers,
    upper_neighbor,
    lower_neighbor,
    turn,
    enclosure,
    cambiata,
    escape,
    trill,
    trill_resolve,
    multiple_mordent,
    appoggiatura,
    double_approach,
    lower_double_approach,
    neighbor_weave,
    double_enclosure,
    delayed_target,
    anticipation,
    grace_pair,
    suspension_shape,
    bariolage,
    pedal_contract,
    pedal_below_above,
    double_pedal,
    upper_octave_pedal,
    low_octave_pedal,
    chord_pedal,
    two_register_pedal,
    walking_pedal,
    pedal_oscillation,
    leap_fill,
    octave_fan,
    octave_tetrachord,
    octave_pairs,
    octave_arch,
    cross_hands,
    double_arch,
    spiral,
    leap_approach,
    folded_run,
    staggered_octave,
    register_echo,
    mirror_cell,
    contrary_wave,
    two_voice_interleave,
    converging_lines,
    diverging_lines,
    imitation_cell,
    response_cell,
    exchange_cell,
    retrograde_answer,
    inverted_answer,
};
