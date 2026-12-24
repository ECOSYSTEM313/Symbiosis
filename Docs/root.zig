pub const oscillators = @import("oscillators.zig");
pub const filters = @import("filters.zig");
pub const cem3340 = @import("cem3340.zig");
pub const ir3109 = @import("ir3109.zig");
test { _ = oscillators; _ = filters; _ = cem3340; _ = ir3109; }
