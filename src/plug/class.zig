//! The class that a host asks an Audio Unit for when it wants to show its window. Only the
//! bundle of the Audio Units has it: a host may have loaded the others as well, and all
//! programs in one process share the names of their classes.
const Text = [*:0]const u8;
const Ref = *anyopaque;
const Size = extern struct { w: f64, h: f64 };
extern fn symbiosisViewFor(Ref, Ref, Ref, Size) callconv(.c) ?Ref;

/// What the compiler of Apple's language writes for a class. One that is made while the
/// program runs belongs to no bundle, and hosts ask the bundle for it.
const Class = extern struct {
    isa: *const anyopaque,
    super: *const anyopaque,
    cache: *const anyopaque,
    table: ?*const anyopaque = null,
    about: *const About,

    const About = extern struct {
        flags: u32,
        start: u32,
        size: u32,
        unused: u32 = 0,
        layout: ?*const anyopaque = null,
        name: Text,
        methods: ?*const Methods = null,
        rest: [4]?*const anyopaque = @splat(null),
    };
    const Method = extern struct { name: Text, types: Text, run: *const anyopaque };
    const Methods = extern struct { size: u32 = @sizeOf(Method), count: u32 = 2, all: [2]Method };
};
const base_class = @extern(*const anyopaque, .{ .name = "OBJC_CLASS_$_NSObject" });
const base_meta = @extern(*const anyopaque, .{ .name = "OBJC_METACLASS_$_NSObject" });
const no_cache = @extern(*const anyopaque, .{ .name = "_objc_empty_cache" });
// The system writes into all of these when it loads the program.
var class_methods linksection("__DATA,__objc_const") = Class.Methods{ .all = .{
    .{ .name = "interfaceVersion", .types = "I@:", .run = @ptrCast(&interfaceVersion) },
    .{ .name = "uiViewForAudioUnit:withSize:", .types = "@@:^{ComponentInstanceRecord=[1q]}{CGSize=dd}", .run = @ptrCast(&symbiosisViewFor) },
} };
var class_about linksection("__DATA,__objc_const") = Class.About{ .flags = 0, .start = 8, .size = 8, .name = "SymbiosisViews", .methods = &class_methods };
var meta_about linksection("__DATA,__objc_const") = Class.About{ .flags = 1, .start = 40, .size = 40, .name = "SymbiosisViews" };
var meta linksection("__DATA,__objc_data") = Class{ .isa = base_meta, .super = base_meta, .cache = no_cache, .about = &meta_about };
var class linksection("__DATA,__objc_data") = Class{ .isa = &meta, .super = base_class, .cache = no_cache, .about = &class_about };
var class_list: *const Class = &class;
var class_info: [2]u32 = .{ 0, 64 };
comptime {
    // Where the system looks for classes.
    @export(&class_list, .{ .name = "symbiosis_class_list", .section = "__DATA,__objc_classlist,regular,no_dead_strip", .visibility = .hidden });
    @export(&class_info, .{ .name = "symbiosis_class_info", .section = "__DATA,__objc_imageinfo,regular,no_dead_strip", .visibility = .hidden });
}
fn interfaceVersion(_: Ref, _: Ref) callconv(.c) c_uint {
    return 0;
}
