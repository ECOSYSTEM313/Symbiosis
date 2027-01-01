//! Swift Protein. Hard sync sweeps through partials above a steady root.
const d = @import("dsp.zig");

pub const spec = d.Spec{
    .name = "Swift",
    .params = .{ "Start", "Reverse", "Body", "Sub", "Heat", "Shade" },
    .defaults = .{ 7, 0, 6, 0, 0, 0 },
    .shape = "Sweep",
    .shift = "Fall",
    .what = "A hard-synced saw sweeps up or down across three octaves.",
    .source = "src/protein/library.zig",
};

// The offset is always nonnegative and no larger than six octaves.
fn ratio(octaves: f32) f32 {
    const n: u32 = @intFromFloat(octaves);
    const f = octaves - @as(f32, @floatFromInt(n));
    const base: f32 = @bitCast((127 + n) << 23);
    return base * (1 + f * (0.69314718 + f * (0.24022651 + f * (0.05550411 + f * (0.00961813 + f * (0.00133336 + f * 0.00016907))))));
}

pub const Voice = struct {
    master: f32 = 0,
    slave: f32 = 0,
    held: f32 = 0,
    bass: f32 = 0,
    env: f32 = 1,
    dc: f32 = 0,
    dark: f32 = 0,

    // Like the Protein's sync operator, delay the output one sample so both
    // sides of the reset can be corrected, including a coincident saw edge.
    fn sync(v: *Voice, base: f32, speed: f32) f32 {
        var phase = v.slave + speed;
        var previous = v.held;
        var bend: f32 = 0;
        v.master += base;
        if (v.master >= 1) {
            v.master -= 1;
            const ago = @min(1, v.master / base);
            var height = phase - speed * ago;
            if (height >= 1) {
                height -= 1;
                const since = @min(1, ago + height / speed);
                previous -= since * since;
                bend += (1 - since) * (1 - since);
            }
            previous -= height * ago * ago;
            bend += height * (1 - ago) * (1 - ago);
            phase = speed * ago;
        } else if (phase >= 1) {
            phase -= 1;
            const ago = @min(1, phase / speed);
            previous -= ago * ago;
            bend = (1 - ago) * (1 - ago);
        }
        v.slave = phase;
        v.held = 2 * phase - 1 + bend;
        return previous;
    }

    pub fn render(v: *Voice, step: f32, p: [8]f32, out: []i32) void {
        const fall = d.decay(20 + 3980 * p[7] * p[7]);
        const drive = 1 + 3 * p[4];
        for (out) |*s| {
            const sweep = d.mix(v.env, 1 - v.env, p[1]);
            const speed = @min(0.49, step * ratio(3 * (p[0] + sweep * p[6])));
            const body = -d.sine(v.master);
            const raw = v.sync(step, speed);
            const tone = d.mix(raw, body, 0.73 * p[2]);
            const hot = d.mix(tone, d.sine(v.bass), 0.52 * p[3]) * drive;
            const driven = hot / (1 + @abs(hot) * p[4]);
            // A non-integer sync ratio shifts the mean level during a sweep.
            v.dc += 0.002615 * (driven - v.dc);
            v.dark += (1 - 0.94 * p[5]) * (driven - v.dc - v.dark);
            s.* = d.q31(v.dark * 0.61);
            v.bass = d.wrap(v.bass + 0.5 * step);
            v.env *= fall;
        }
    }
};
