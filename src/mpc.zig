//! One device of Symbiosis as a plug-in for an Akai MPC. `zig build mpc` makes one of
//! these for each entry of `mpc/list.zig` and each processor. See Docs/MPC.md.
const std = @import("std");
const word = @import("options").device;
const List = @import("mpc/list.zig");
const abi = @import("mpc/abi.zig");
const Device = if (List.aboutOf(word).instrument)
    @import("mpc/synth.zig").Synth(word)
else
    @import("mpc/effect.zig").Effect(@field(@import("fx").Kind, word));

/// Whoever loads this looks after crashes and threads himself.
pub const std_options: std.Options = .{ .signal_stack_size = null, .enable_segfault_handler = false };
/// An instrument brings the rack along, but of that only the parts that it is made of.
pub fn has(comptime kind: []const u8) bool {
    comptime {
        // Its recordings are asked for before the list of devices is there.
        if (std.mem.eql(u8, kind, "grain")) return std.mem.eql(u8, word, "grain");
        @setEvalBranchQuota(1_000_000);
        const d = @import("plug/shelf.zig").byWord(word) orelse return false;
        var i: usize = 0;
        while (d.part(i)) |k| : (i += 1) if (std.mem.eql(u8, @tagName(k), kind)) return true;
        return false;
    }
}

export fn VSTPluginMain(host: ?*const abi.Ask) ?*abi.Effect {
    return @import("mpc/shell.zig").Shell(Device).create(std.heap.c_allocator, host) catch null;
}

comptime {
    // What an instrument brings along of the rack knows functions that only a Mac has.
    if (@import("builtin").os.tag != .macos) _ = @import("elsewhere.zig");
}

test {
    _ = List;
    _ = abi;
    _ = @import("mpc/tests.zig");
}
