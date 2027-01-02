//! Rack adapter. Keep patch layout, circuit state and panel drawing independent.
const std = @import("std");
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const lib = @import("primitives.zig");
const Faraday = @import("../faraday1x/dsp.zig");
const Vidar = @import("../vidar_e1/dsp.zig");
const WitchKing = @import("../witch_king/dsp.zig");
const Daphne = @import("../daphne_ex/dsp.zig");
pub const Kind = lib.Kind;
const Self = @This();
pub const family = @import("kinds.zig").family;
pub fn describe(k: Kind) *const Module.Descriptor {
    return switch (k) {
        inline else => |key| &@field(switch (comptime family(key)) {
            .faraday1x => @import("../faraday1x/modules.zig"),
            .vidar_e1 => @import("../vidar_e1/modules.zig"),
            .digitalis_x => @import("../digitalis_x/modules.zig"),
            .substation01 => @import("../substation01/modules.zig"),
            .daphne_ex => @import("../daphne_ex/modules.zig"),
            .witch_king => @import("../witch_king/modules.zig"),
            .bode21 => @import("../bode21/modules.zig"),
            .scorpio900 => @import("../scorpio900/modules.zig"),
        }, @tagName(key)),
    };
}
pub const Lane = union(enum) {
    east: Faraday,
    west: Vidar,
    pioneer: Daphne,
    witch: WitchKing,
    bode: @import("../bode21/dsp.zig"),
    diy: @import("diy.zig"),
    pub fn init(k: Kind, seed: u32, filters: ?*WitchKing.Bank) Lane {
        return switch (family(k)) {
            .faraday1x => .{ .east = .{ .random = .{ .seed = seed } } },
            .vidar_e1 => .{ .west = .{ .random = .{ .seed = seed + 101 } } },
            .daphne_ex => .{ .pioneer = .{ .random = .{ .seed = seed + 997 } } },
            .witch_king => .{ .witch = .{ .filters = filters } },
            .bode21 => .{ .bode = .{} },
            else => .{ .diy = .{ .random = .{ .seed = seed + 211 } } },
        };
    }
    pub fn tick(l: *Lane, k: Kind, p: lib.Params, x: lib.Frame, fs: f32, connected: [2]bool) lib.Frame {
        return switch (l.*) {
            inline else => |*c| c.tick(k, p, x, fs, connected),
        };
    }
};
kind: Kind,
memory: []f32 = &.{},
// Keep the two oversampled filter banks out of every other workshop lane.
banks: ?*[sig.voices]WitchKing.Bank = null,
lanes: [sig.voices]Lane = undefined,
fn reset(s: *Self) void {
    for (&s.lanes, 0..) |*l, i| {
        const seed: u32 = @intCast(751 + 7919 * i);
        const bank = if (s.banks) |all| blk: {
            all[i] = .{ .{}, .{} };
            break :blk &all[i];
        } else null;
        l.* = Lane.init(s.kind, seed, bank);
        if (s.memory.len != 0) {
            const size = s.memory.len / sig.voices;
            l.pioneer.buffer = s.memory[i * size ..][0..size];
        }
    }
}
pub fn create(a: std.mem.Allocator, k: Kind, rate: f32) !*Self {
    const s = try a.create(Self);
    errdefer a.destroy(s);
    s.* = .{ .kind = k };
    const size = Daphne.storage(k, rate);
    if (size != 0) s.memory = try a.alloc(f32, size * sig.voices);
    if (k == .dl_filter) s.banks = try a.create([sig.voices]WitchKing.Bank);
    s.reset();
    return s;
}
pub fn destroy(s: *Self, a: std.mem.Allocator) void {
    if (s.memory.len != 0) a.free(s.memory);
    if (s.banks) |all| a.destroy(all);
    a.destroy(s);
}
pub fn process(s: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) {
        _ = m.follow(ctx.frames);
        if (in.rewired) s.reset();
    }
    const p = @import("../../vintage.zig").panelValues(m);
    const fs: f32 = @floatCast(m.rate);
    if (s.kind == .b21_voc or s.kind == .b21_bank) {
        for (s.lanes[0..in.voices]) |*l| for (&l.bode.panel, 8..) |*v, i| {
            v.* = if (s.kind == .b21_voc) @floatFromInt(m.nearest(i)) else m.smooth[i];
        };
    }
    for (s.lanes[0..in.voices], 0..) |*l, n| for (from..to) |i| {
        var x: lib.Frame = @splat(0);
        for (m.about.in, 0..) |port, j| {
            if (port.type == .cv) {
                x[j] = lib.clamp(in.cvAt(j, n, i), -12, 12);
            } else {
                const stereo = Module.finite(in.get(j, n, i));
                x[j] = lib.clamp(0.5 * (stereo[0] + stereo[1]), -16, 16);
            }
        }
        if ((s.kind == .fx_gain or s.kind == .ve_gain or s.kind == .dx_vca or s.kind == .st_vca or s.kind == .sc_vca or s.kind == .de_key or s.kind == .b21_gain) and in.count[3] == 0) x[3] = 1;
        const y = l.tick(s.kind, p, x, fs, .{ in.count[0] != 0, in.count[1] != 0 });
        for (m.about.out, 0..) |port, j| {
            if (port.type == .cv) m.out[j].cv.data[n][i] = y[j] else m.out[j].audio.data[n][i] = sig.both(y[j]);
        }
    };
}
