pub const Kind = enum { fx_core, fx_air, fx_ring, fx_poles, fx_modes, fx_env, fx_gain, ve_core, ve_slope, ve_step, ve_math, ve_fold, ve_q, ve_phase, ve_gain, dx_osc, dx_lfo, dx_env, dx_sum, dx_vcf, dx_vca, st_osc, st_lfo, st_env, st_mix, st_vcf, st_vca, sc_osc, sc_lfo, sc_hold, sc_env, sc_ring, sc_vcf, sc_multi, sc_vca, de_motor, de_film, de_relay, de_pad, de_bank, de_life, de_bus, de_key, de_spring, de_tape };
pub const Family = enum { faraday1x, vidar_e1, digitalis_x, substation01, scorpio900, daphne_ex };
pub fn family(k: Kind) Family {
    return switch (k) {
        .fx_core, .fx_air, .fx_ring, .fx_poles, .fx_modes, .fx_env, .fx_gain => .faraday1x,
        .ve_core, .ve_slope, .ve_step, .ve_math, .ve_fold, .ve_q, .ve_phase, .ve_gain => .vidar_e1,
        .dx_osc, .dx_lfo, .dx_env, .dx_sum, .dx_vcf, .dx_vca => .digitalis_x,
        .st_osc, .st_lfo, .st_env, .st_mix, .st_vcf, .st_vca => .substation01,
        .sc_osc, .sc_lfo, .sc_hold, .sc_env, .sc_ring, .sc_vcf, .sc_multi, .sc_vca => .scorpio900,
        .de_motor, .de_film, .de_relay, .de_pad, .de_bank, .de_life, .de_bus, .de_key, .de_spring, .de_tape => .daphne_ex,
    };
}
