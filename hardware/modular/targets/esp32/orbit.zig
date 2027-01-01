//! Orbit S3. Two detuned triangle oscillators with a variable harmonic
//! blend and a moving stereo image. All persistent state lives in Voice.
pub const id = "orbit_s3";
pub const name = "Orbit S3";
pub const defaults = [4]f32{ 0.25, 0.4, 0.25, 0.3 };

pub const Voice = struct {
    inv_rate: f32,
    phase: f32 = 0,
    twin: f32 = 0,
    envelope: f32 = 0,

    pub fn init(rate: f32) Voice {
        return .{ .inv_rate = 1 / rate };
    }

    pub fn active(v: *const Voice) bool {
        return v.envelope > 0;
    }

    fn advance(phase: *f32, step: f32) f32 {
        phase.* += step;
        if (phase.* >= 1) phase.* -= 1;
        return 1 - 4 * @abs(phase.* - 0.5);
    }

    pub fn sample(v: *Voice, knobs: [4]f32, hz: f32, gate: bool) [2]f32 {
        const harmonic, const spread, const attack, const release = knobs;
        const delta = v.inv_rate * (if (gate) 1024 - 1020 * attack else -(80 - 78 * release));
        v.envelope += delta;
        if (v.envelope > 1) v.envelope = 1;
        if (v.envelope <= 0) {
            v.envelope = 0;
            return .{ 0, 0 };
        }
        const step = hz * v.inv_rate;
        const a = advance(&v.phase, step);
        const b = advance(&v.twin, step * (1 + 0.018 * spread));
        const mid = (a + b) * 0.5;
        const side = (a - b) * 0.5 * spread;
        const octave = @abs(a) + @abs(b) - 1;
        const center = mid + harmonic * (octave - mid);
        const gain = v.envelope * 0.4;
        return .{ (center + side) * gain, (center - side) * gain };
    }
};
