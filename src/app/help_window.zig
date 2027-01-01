//! Offline controller quick references. PDFKit keeps the text sharp when
//! zooming and provides the original vector document to the print dialog.
const std = @import("std");
const Cards = @import("help_cards.zig");
const cocoa = @import("cocoa.zig");
const Displays = @import("displays.zig");
const Obj = cocoa.Obj;
const Rect = cocoa.Rect;
const call = cocoa.call;
const class = cocoa.objc_getClass;
const string = cocoa.string;

// Direct references keep PDFKit linked even with dead stripping enabled.
extern var @"OBJC_CLASS_$_PDFDocument": u8;
extern var @"OBJC_CLASS_$_PDFView": u8;

const Viewer = struct { window: Obj, pdf: Obj };
var viewers: [Cards.all.len]?Viewer = @splat(null);

fn document(card: Cards.Card) !Obj {
    const title = string(card.title());
    const bundle = call(Obj, class("NSBundle"), "mainBundle", .{});
    const url = call(?Obj, bundle, "URLForResource:withExtension:", .{ title, string("pdf") }) orelse blk: {
        // A development run from the checkout has no bundle. An installed
        // copy must use its signed resources even if the current folder moves.
        if (call(?Obj, bundle, "bundleIdentifier", .{}) != null) return error.MissingCard;
        const filename = call(Obj, title, "stringByAppendingPathExtension:", .{string("pdf")});
        const path = call(Obj, string("Docs"), "stringByAppendingPathComponent:", .{filename});
        break :blk call(Obj, class("NSURL"), "fileURLWithPath:", .{path});
    };
    const pdf = call(?Obj, call(Obj, &@"OBJC_CLASS_$_PDFDocument", "alloc", .{}), "initWithURL:", .{url}) orelse return error.MissingCard;
    if (call(usize, pdf, "pageCount", .{}) == 0) {
        call(void, pdf, "release", .{});
        return error.EmptyCard;
    }
    return pdf;
}

fn rect(x: f64, y: f64, w: f64, h: f64) Rect {
    return .{ .origin = .{ .x = x, .y = y }, .size = .{ .w = w, .h = h } };
}

fn create(card: Cards.Card, target: Obj, parent: Obj) !Viewer {
    const doc = try document(card);
    defer call(void, doc, "release", .{});
    const bounds = Displays.area(parent);
    const w = @min(bounds.size.w - 32, 800);
    const h = @min(bounds.size.h - 56, 1040);
    const window = call(Obj, call(Obj, class("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ rect(0, 0, w, h), @as(usize, 15), @as(usize, 2), false });
    call(void, window, "setReleasedWhenClosed:", .{false});
    call(void, window, "setContentMinSize:", .{cocoa.Size{ .w = 420, .h = 320 }});
    call(void, window, "setTitle:", .{string(card.title())});
    call(void, window, "setCollectionBehavior:", .{@as(usize, 1 << 8)}); // Full-screen auxiliary.
    const content = call(Obj, window, "contentView", .{});
    const pdf = call(Obj, call(Obj, &@"OBJC_CLASS_$_PDFView", "alloc", .{}), "initWithFrame:", .{rect(0, 42, w, h - 42)});
    defer call(void, pdf, "release", .{});
    call(void, pdf, "setAutoresizingMask:", .{@as(usize, 2 | 16)});
    call(void, content, "addSubview:", .{pdf});
    call(void, pdf, "setDocument:", .{doc});
    call(void, pdf, "setAutoScales:", .{true});

    // NSView coordinates start at the bottom. Keep the controls accessible
    // while the document scrolls, including on a small secondary display.
    const Button = struct { title: cocoa.Text, action: cocoa.Text, x: f64, native: bool = false };
    for ([_]Button{
        .{ .title = "Zoom Out", .action = "zoomOut:", .x = 10, .native = true },
        .{ .title = "Fit Page", .action = "fitHelpCard:", .x = 110 },
        .{ .title = "Zoom In", .action = "zoomIn:", .x = 210, .native = true },
        .{ .title = "Print…", .action = "printHelpCard:", .x = w - 108 },
    }) |b| {
        const button = call(Obj, class("NSButton"), "buttonWithTitle:target:action:", .{ string(b.title), if (b.native) pdf else target, cocoa.sel_registerName(b.action) });
        call(void, button, "setFrame:", .{rect(b.x, 5, 98, 32)});
        call(void, button, "setTag:", .{@as(isize, @backingInt(card))});
        call(void, button, "setAutoresizingMask:", .{@as(usize, if (b.x == w - 108) 1 | 32 else 4 | 32)});
        call(void, content, "addSubview:", .{button});
    }
    Displays.center(window, bounds);
    return .{ .window = window, .pdf = pdf };
}

pub fn show(card: Cards.Card, target: Obj, parent: Obj) !void {
    const slot = &viewers[@backingInt(card)];
    if (slot.* == null) slot.* = try create(card, target, parent);
    const w = slot.*.?.window;
    Displays.recoverPane(w, false);
    call(void, w, "makeKeyAndOrderFront:", .{@as(?Obj, null)});
}

fn targetPdf(item: Obj) ?Obj {
    const i = std.math.cast(usize, call(isize, item, "tag", .{})) orelse return null;
    if (i >= viewers.len) return null;
    return (viewers[i] orelse return null).pdf;
}

pub fn fit(_: Obj, _: Obj, item: Obj) callconv(.c) void {
    const pdf = targetPdf(item) orelse return;
    call(void, pdf, "setAutoScales:", .{true});
}

pub fn print(_: Obj, _: Obj, item: Obj) callconv(.c) void {
    const pdf = targetPdf(item) orelse return;
    const settings = call(Obj, class("NSPrintInfo"), "sharedPrintInfo", .{});
    call(void, pdf, "printWithInfo:autoRotate:pageScaling:", .{ settings, true, @as(isize, 2) });
}

pub fn shutdown() void {
    for (&viewers) |*slot| {
        const v = slot.* orelse continue;
        call(void, v.window, "close", .{});
        call(void, v.window, "release", .{});
        slot.* = null;
    }
}

test "quick reference PDFs open offline with readable pages" {
    const pool = call(Obj, class("NSAutoreleasePool"), "new", .{});
    defer call(void, pool, "drain", .{});
    for (Cards.all) |card| {
        const doc = try document(card);
        defer call(void, doc, "release", .{});
        const content = call(?Obj, doc, "string", .{}) orelse return error.NoText;
        try std.testing.expect(call(usize, content, "length", .{}) > 60);
    }
}
