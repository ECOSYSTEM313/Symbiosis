//! Words as something to sing: how they sound, where their syllables are, what they
//! rhyme with, and how they lie on notes.
pub const phone = @import("phone.zig");
pub const book = @import("book.zig");
pub const say = @import("say.zig");
pub const cut = @import("cut.zig");
pub const rhyme = @import("rhyme.zig");
pub const meter = @import("meter.zig");
pub const Sheet = @import("sheet.zig");
pub const Recital = @import("recital.zig");
pub const Spoken = @import("spoken.zig");
pub const Voice = @import("voice.zig");
pub const fit = @import("fit.zig");
pub const timed = @import("timed.zig");
test {
    _ = fit;
    _ = timed;
    _ = Sheet;
    _ = Recital;
    _ = rhyme;
    _ = meter;
    _ = cut;
    _ = phone;
    _ = book;
    _ = say;
    _ = Voice;
}
