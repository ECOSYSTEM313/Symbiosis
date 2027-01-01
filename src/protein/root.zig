//! Proteins: small devices that people make themselves, from blocks or from text. Nothing
//! here knows of the rack or of the window.
pub const blocks = @import("blocks.zig");
pub const modular = @import("modular.zig");
pub const Program = @import("code.zig");
pub const Run = @import("run.zig");
pub const Trial = @import("trial.zig");
pub const Sheet = @import("sheet.zig");
pub const library = @import("library.zig");
pub const Sort = blocks.Sort;
pub const Op = blocks.Op;
test {
    _ = blocks;
    _ = modular;
    _ = Program;
    _ = Run;
    _ = Trial;
    _ = Sheet;
    _ = library;
    _ = @import("tests.zig");
}
