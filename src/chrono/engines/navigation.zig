const t = @import("torus/torus.zig");
const h = @import("harmony/harmony.zig");
const tl = @import("timeline.zig");
pub const Navigation = struct {
    axis: h.Pc = 2,
    fifth_index: i16 = 0,
    mirrored: bool = false,
    pub fn tonic(self: Navigation) h.Pc {
        return h.pc(t.pitch(self.axis, self.fifth_index));
    }
    pub fn outputPc(self: Navigation, p: h.Pc) h.Pc {
        return if (self.mirrored) h.pc(t.mirror(self.axis, p)) else p;
    }
    pub fn outputMask(self: Navigation, m: h.Mask) h.Mask {
        return if (self.mirrored) h.reflect(m, 2 * @as(i32, self.axis)) else m;
    }
};
/// Reflect all pitched lanes about a common pitch-class axis. Pick an integer
/// octave of that axis per lane, so a whole phrase stays near its old register.
/// Percussion is invariant. Octave placement may subsequently be orchestrated.
pub fn reflectPhrase(notes: []tl.Span, axis: h.Pc) error{RangeImpossible}!void {
    return reflectVoices(notes, axis, tl.roles - 1);
}
pub fn reflectVoices(notes: []tl.Span, axis: h.Pc, count: usize) error{RangeImpossible}!void {
    for (0..count) |voice| {
        var lo: i32 = 128;
        var hi: i32 = -1;
        for (notes) |n| {
            if (n.voice == voice) {
                lo = @min(lo, n.midi);
                hi = @max(hi, n.midi);
            }
        }
        if (hi < 0) continue;
        var a: i32 = axis;
        var best: ?i32 = null;
        var cost: u32 = 0xffffffff;
        while (a <= 127) : (a += 12) {
            if (2 * a - hi < 0 or 2 * a - lo > 127) continue;
            const c = @abs(2 * a - lo - hi);
            if (c < cost) {
                cost = c;
                best = a;
            }
        }
        const center = best orelse return error.RangeImpossible;
        for (notes) |*n| {
            if (n.voice == voice) n.midi = @intCast(2 * center - @as(i32, n.midi));
        }
    }
}
