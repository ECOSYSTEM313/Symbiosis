pub const Kind = enum { fx_core, fx_air, fx_ring, fx_poles, fx_modes, fx_env, fx_gain, ve_core, ve_slope, ve_step, ve_math, ve_fold, ve_q, ve_phase, ve_gain, dx_osc, dx_lfo, dx_env, dx_sum, dx_vcf, dx_vca, st_osc, st_lfo, st_env, st_mix, st_vcf, st_vca, sc_osc, sc_lfo, sc_hold, sc_env, sc_ring, sc_vcf, sc_multi, sc_vca, de_motor, de_film, de_relay, de_pad, de_bank, de_life, de_bus, de_key, de_spring, de_tape, b21_bank, b21_voc, b21_caps, b21_asr, b21_phase, b21_shift, b21_osc, b21_shape, b21_clip, b21_ladder, b21_gain, b21_env, b21_svf, b21_noise, b21_hold, b21_pll, b21_walk, b21_rect, b21_clock, b21_seq, b21_quant, b21_cells, b21_matrix, dl_source, dl_env, dl_filter };
pub const Family = enum { faraday1x, vidar_e1, digitalis_x, substation01, scorpio900, daphne_ex, bode21, witch_king };
pub fn family(k: Kind) Family {
    return switch (k) {
        .fx_core, .fx_air, .fx_ring, .fx_poles, .fx_modes, .fx_env, .fx_gain => .faraday1x,
        .ve_core, .ve_slope, .ve_step, .ve_math, .ve_fold, .ve_q, .ve_phase, .ve_gain => .vidar_e1,
        .dx_osc, .dx_lfo, .dx_env, .dx_sum, .dx_vcf, .dx_vca => .digitalis_x,
        .st_osc, .st_lfo, .st_env, .st_mix, .st_vcf, .st_vca => .substation01,
        .sc_osc, .sc_lfo, .sc_hold, .sc_env, .sc_ring, .sc_vcf, .sc_multi, .sc_vca => .scorpio900,
        .de_motor, .de_film, .de_relay, .de_pad, .de_bank, .de_life, .de_bus, .de_key, .de_spring, .de_tape => .daphne_ex,
        .b21_bank, .b21_voc, .b21_caps, .b21_asr, .b21_phase, .b21_shift, .b21_osc, .b21_shape, .b21_clip, .b21_ladder, .b21_gain, .b21_env, .b21_svf, .b21_noise, .b21_hold, .b21_pll, .b21_walk, .b21_rect, .b21_clock, .b21_seq, .b21_quant, .b21_cells, .b21_matrix => .bode21,
        .dl_source, .dl_env, .dl_filter => .witch_king,
    };
}
