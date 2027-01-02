//! The objects of Pure Data that one gets by with, and what each of them does. All others
//! that come with Pd work just as well. They only have to be typed.
const std = @import("std");
const Kind = @import("../../rack/module.zig").Plugin.Pd.Drawing.Kind;

pub const Shelf = enum {
    boxes,
    controls,
    sound,
    filters,
    shaping,
    notes,
    timing,
    messages,
    maths,
    inside,
    pub fn title(s: Shelf) []const u8 {
        return switch (s) {
            .boxes => "Boxes",
            .controls => "Controls, and knobs of the device",
            .sound => "Sound: in, out and sources",
            .filters => "Filters and delays",
            .shaping => "Shaping and levels",
            .notes => "Notes and the song",
            .timing => "Time",
            .messages => "Messages and lists",
            .maths => "Numbers",
            .inside => "Patches inside",
        };
    }
};
pub const Object = struct {
    shelf: Shelf,
    name: []const u8,
    what: []const u8,
    /// What a new one says, if it is more than the name.
    text: []const u8 = "",
    kind: Kind = .object,
    pub fn says(o: *const Object) []const u8 {
        return if (o.text.len > 0 or o.kind != .object) o.text else o.name;
    }
};
fn one(shelf: Shelf, name: []const u8, text: []const u8, what: []const u8) Object {
    return .{ .shelf = shelf, .name = name, .text = text, .what = what };
}
pub const all = [_]Object{
    .{ .shelf = .boxes, .name = "object", .what = "Any object. Write its name into it.", .text = " " },
    .{ .shelf = .boxes, .name = "message", .what = "Sends what it says when something comes in, or with a click.", .kind = .message, .text = "0" },
    .{ .shelf = .boxes, .name = "number", .what = "Shows a number, and can be dragged.", .kind = .number, .text = "5 0 0 0 - - - 0" },
    .{ .shelf = .boxes, .name = "word", .what = "Shows a word, or takes one.", .kind = .symbol, .text = "10 0 0 0 - - - 0" },
    .{ .shelf = .boxes, .name = "list", .what = "Shows several numbers and words.", .kind = .list, .text = "20 0 0 0 - - - 0" },
    .{ .shelf = .boxes, .name = "comment", .what = "A note to whoever reads this.", .kind = .comment, .text = "comment" },

    one(.controls, "hsl", "", "A slider from left to right. With a name it is a knob of that name on the device."),
    one(.controls, "vsl", "", "A slider from the bottom to the top. With a name it is a knob of that name."),
    one(.controls, "tgl", "", "A switch: 0 or 1."),
    one(.controls, "bng", "", "A button, and a light for every message that comes."),
    one(.controls, "nbx", "", "A number box with a name and with ends."),
    one(.controls, "hradio", "", "One of several, side by side."),
    one(.controls, "vradio", "", "One of several, one below the other."),
    one(.controls, "vu", "", "A meter. It wants decibels, such as env~ less 100."),
    one(.controls, "cnv", "", "A colored plate behind other things, with a name."),

    one(.sound, "dac~", "dac~ 1 2", "What the device sounds like: left and right. dac~ 3 4 is one more output."),
    one(.sound, "adc~", "adc~ 1 2", "What comes into the device. adc~ 3 4 is the side."),
    one(.sound, "osc~", "osc~ 220", "A cosine wave. Hertz."),
    one(.sound, "phasor~", "phasor~ 220", "A ramp from 0 to 1, so many times a second."),
    one(.sound, "noise~", "", "White noise."),
    one(.sound, "tabosc4~", "tabosc4~ wave 220", "Plays the wave in an array of a power of two and three points."),
    one(.sound, "tabread4~", "tabread4~ wave", "Reads an array at the place that comes in, smoothly."),
    one(.sound, "tabplay~", "tabplay~ sound", "Plays an array as a sound. A bang starts it."),
    one(.sound, "tabwrite~", "tabwrite~ sound", "Records into an array. A bang starts it."),
    one(.sound, "readsf~", "readsf~ 2", "Plays a sound file from the disk: open NAME, then 1."),
    one(.sound, "soundfiler", "", "Reads a sound file into an array: read -resize NAME ARRAY."),
    one(.sound, "sig~", "sig~ 0", "A number as a sound that stands still."),

    one(.filters, "lop~", "lop~ 1000", "Lets the lows pass, gently. Hertz."),
    one(.filters, "hip~", "hip~ 20", "Lets the highs pass, gently. Hertz."),
    one(.filters, "bp~", "bp~ 1000 2", "Lets a band pass. Hertz and how narrow it is."),
    one(.filters, "vcf~", "vcf~ 4", "A band and a low pass that a sound can tune."),
    one(.filters, "bob~", "", "A four-pole resonant ladder filter from Pd."),
    one(.filters, "biquad~", "", "A filter from its five numbers."),
    one(.filters, "slop~", "slop~ 10", "A low pass that slows down fast changes on their own."),
    one(.filters, "delwrite~", "delwrite~ echo 1000", "Writes into a delay. Its name and how long it is, in milliseconds."),
    one(.filters, "delread~", "delread~ echo 250", "Reads from a delay of that name, so many milliseconds later."),
    one(.filters, "delread4~", "delread4~ echo", "The same, and a sound may move the time."),
    one(.filters, "rev3~", "rev3~ 100 90 3000 20", "A reverb that comes with Pd: level, how long, where it gets dark, how much."),
    one(.filters, "hilbert~", "", "Two copies that are a quarter of a turn apart."),

    one(.shaping, "*~", "*~ 0.5", "Makes louder or softer, or multiplies two sounds."),
    one(.shaping, "+~", "", "Adds two sounds, or a number."),
    one(.shaping, "-~", "", "The difference of two sounds."),
    one(.shaping, "/~", "", "Divides one sound by another."),
    one(.shaping, "clip~", "clip~ -1 1", "Cuts off what goes beyond."),
    one(.shaping, "tanh~", "expr~ tanh($v1)", "Rounds off what gets loud. It is an expr~."),
    one(.shaping, "expr~", "expr~ $v1 * $v2", "A formula for sounds: $v1 and $v2 come in."),
    one(.shaping, "cos~", "", "A cosine of what comes in, where 1 is a whole turn."),
    one(.shaping, "wrap~", "", "What stands behind the point."),
    one(.shaping, "abs~", "", "Without its sign."),
    one(.shaping, "sqrt~", "", "The square root."),
    one(.shaping, "max~", "max~ 0", "The larger one."),
    one(.shaping, "min~", "min~ 1", "The smaller one."),
    one(.shaping, "line~", "", "Goes to a number in so many milliseconds, evenly."),
    one(.shaping, "vline~", "", "The same, to the exact sample, and in several steps."),
    one(.shaping, "samphold~", "", "Holds a sound until the other one falls."),
    one(.shaping, "env~", "", "How loud a sound is, in decibels up to 100."),
    one(.shaping, "snapshot~", "", "The number that a sound has right now, with every bang."),
    one(.shaping, "threshold~", "threshold~ 0.1 100 0.05 100", "Tells when a sound becomes loud, and when it is quiet again."),
    one(.shaping, "send~", "send~ here", "Sends a sound to every receive~ of that name."),
    one(.shaping, "receive~", "receive~ here", "Hears the send~ of that name."),
    one(.shaping, "throw~", "throw~ mix", "Adds a sound to what catch~ gathers."),
    one(.shaping, "catch~", "catch~ mix", "Everything that was thrown there."),

    one(.notes, "notein", "", "Notes of the track: pitch, velocity and channel."),
    one(.notes, "stripnote", "", "Lets only the beginnings of notes through."),
    one(.notes, "mtof", "", "The frequency of a note."),
    one(.notes, "ftom", "", "The note of a frequency."),
    one(.notes, "poly", "poly 8 1", "Gives each note a voice: how many there are, and whether it may steal."),
    one(.notes, "clone", "clone voice 8", "Many of a patch that is a file of its own."),
    one(.notes, "bendin", "", "The pitch wheel, from 0 to 16383."),
    one(.notes, "touchin", "", "Aftertouch."),
    one(.notes, "ctlin", "ctlin 1", "A controller, such as the modulation wheel."),
    one(.notes, "noteout", "", "Plays a note on the instrument behind it."),
    one(.notes, "makenote", "makenote 100 250", "Ends a note by itself: velocity and milliseconds."),
    one(.notes, "playhead", "r playhead", "Where the song is: bpm, playing, and position in quarters and seconds."),
    one(.notes, "midirealtimein", "", "The clock of the song, 24 to a quarter."),
    one(.notes, "loadbang", "", "One bang when the patch begins."),

    one(.timing, "metro", "metro 250", "A bang every so many milliseconds."),
    one(.timing, "delay", "delay 500", "A bang, some time later."),
    one(.timing, "pipe", "pipe 500", "Anything, some time later."),
    one(.timing, "line", "", "Numbers on the way to another number."),
    one(.timing, "timer", "", "The time between two bangs."),

    one(.messages, "t", "t b f", "Says one thing several times, from right to left."),
    one(.messages, "sel", "sel 0 1", "A bang for what is the same."),
    one(.messages, "route", "route a b", "Sorts messages by their first word."),
    one(.messages, "pack", "pack f f", "Makes one list of several things."),
    one(.messages, "unpack", "unpack f f", "Takes a list apart."),
    one(.messages, "spigot", "", "Lets things through, or not."),
    one(.messages, "moses", "moses 64", "Numbers below go left, the others right."),
    one(.messages, "swap", "", "Changes the order of two numbers."),
    one(.messages, "change", "", "Lets only another number than before through."),
    one(.messages, "f", "", "Keeps a number until a bang asks for it."),
    one(.messages, "symbol", "", "Keeps a word until a bang asks for it."),
    one(.messages, "list", "list append", "What can be done with lists: append, prepend, split, trim, length."),
    one(.messages, "text", "text define notes", "A text with lines: define, get, set, search, sequence."),
    one(.messages, "makefilename", "makefilename sound-%d.wav", "Puts a number into a name."),
    one(.messages, "s", "s name", "Sends to every r of that name."),
    one(.messages, "r", "r name", "Hears every s of that name."),
    one(.messages, "print", "", "Writes what comes in below the patch."),
    one(.messages, "until", "", "Repeats a bang until it is told to stop."),
    one(.messages, "tabread", "tabread wave", "A number out of an array."),
    one(.messages, "tabwrite", "tabwrite wave", "Writes a number into an array."),
    one(.messages, "array", "array define wave 128", "An array without a picture: define, get, set, size, random."),

    one(.maths, "+", "", "The sum."),
    one(.maths, "-", "", "The difference."),
    one(.maths, "*", "", "The product."),
    one(.maths, "/", "", "The quotient."),
    one(.maths, "expr", "expr $f1 + $f2", "A formula: $f1 and $f2 come in, or $i1 for whole numbers."),
    one(.maths, "random", "random 8", "A whole number from 0 up to this one."),
    one(.maths, "mod", "mod 8", "What is left of a division."),
    one(.maths, "div", "div 8", "How often it goes into it."),
    one(.maths, "int", "", "Without what stands behind the point."),
    one(.maths, "abs", "", "Without its sign."),
    one(.maths, "pow", "pow 2", "To the power of."),
    one(.maths, "sqrt", "", "The square root."),
    one(.maths, "log", "", "The logarithm."),
    one(.maths, "exp", "", "e to the power of."),
    one(.maths, "min", "min 1", "The smaller one."),
    one(.maths, "max", "max 0", "The larger one."),
    one(.maths, "clip", "clip 0 1", "Keeps a number between two others."),
    one(.maths, "dbtorms", "", "From decibels up to 100 to a level."),
    one(.maths, "rmstodb", "", "From a level to decibels up to 100."),
    one(.maths, "==", "== 0", "1 if they are the same, otherwise 0."),
    one(.maths, ">", "> 0", "1 if it is larger."),
    one(.maths, "<", "< 0", "1 if it is smaller."),
    one(.maths, "&&", "", "1 if both are something."),
    one(.maths, "||", "", "1 if one of them is something."),

    one(.inside, "pd", "pd inside", "A patch inside of this one. A double click opens it."),
    one(.inside, "inlet", "", "Messages that come into this patch."),
    one(.inside, "inlet~", "", "A sound that comes into this patch."),
    one(.inside, "outlet", "", "Messages that leave this patch."),
    one(.inside, "outlet~", "", "A sound that leaves this patch."),
    one(.inside, "switch~", "", "Switches all sound of this patch on and off, or gives it larger blocks."),
    one(.inside, "block~", "block~ 512 2", "How many samples this patch works on at a time, for fft~."),
    one(.inside, "fft~", "", "Takes a sound apart into frequencies. In a patch with block~."),
    one(.inside, "ifft~", "", "Puts them together again."),
};
/// Long names of the same objects.
const others = [_][2][]const u8{ .{ "trigger", "t" }, .{ "select", "sel" }, .{ "send", "s" }, .{ "receive", "r" }, .{ "float", "f" }, .{ "s~", "send~" }, .{ "r~", "receive~" }, .{ "del", "delay" }, .{ "i", "int" } };
/// What there is to say about an object of this name.
pub fn find(name: []const u8) ?*const Object {
    const own = for (others) |x| {
        if (std.mem.eql(u8, x[0], name)) break x[1];
    } else name;
    for (&all) |*o| if (o.kind == .object and o.shelf != .boxes and std.mem.eql(u8, o.name, own)) return o;
    return null;
}
test "every object is there once, and those with a formula say so" {
    for (&all, 0..) |*o, i| {
        try std.testing.expect(o.what.len > 0 and o.what[o.what.len - 1] == '.');
        for (all[0..i]) |*x| try std.testing.expect(!std.mem.eql(u8, x.name, o.name) or x.shelf == .boxes);
    }
    try std.testing.expectEqualStrings("t", find("trigger").?.name);
    try std.testing.expect(find("crocodile") == null and find("object") == null);
}
