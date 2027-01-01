//! The browser lists factory mappings even when their hardware is offline.
//! Browsing a surface never assigns it to a live port.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Profiles = @import("../midi_profiles.zig");
const Makers = @import("../surface/makers.zig");

pub const Company = enum {
    ableton,
    akai,
    arturia,
    behringer,
    djtechtools,
    korg,
    mackie,
    monome,
    novation,
    pioneer,
    presonus,
    roland,
    symbiosis,
    custom,

    pub fn name(c: Company) []const u8 {
        return switch (c) {
            .ableton => "Ableton",
            .akai => "Akai",
            .arturia => "Arturia",
            .behringer => "Behringer",
            .djtechtools => "DJ TechTools",
            .korg => "Korg",
            .mackie => "Mackie",
            .monome => "monome",
            .novation => "Novation",
            .pioneer => "Pioneer DJ",
            .presonus => "PreSonus",
            .roland => "Roland",
            .symbiosis => "Symbiosis",
            .custom => "My mappings",
        };
    }
};

pub const Target = union(enum) {
    xd,
    sh4d,
    wing,
    analog: @import("../analog_synth.zig").Model,
    oscillator: u4,
    synth: @import("../synth_editor.zig").Model,
    pro800: @import("../pro800.zig").Firmware,
    widget,
    surface: u16,
    profile: u16,
};

pub const Item = struct { company: Company, name: []const u8, target: Target, also: []const u8 = "" };

fn manufacturer(name: []const u8) Company {
    const starts = std.mem.startsWith;
    for (std.enums.values(Company)) |c| if (starts(u8, name, c.name())) return c;
    if (starts(u8, name, "Launch")) return .novation;
    if (starts(u8, name, "Push")) return .ableton;
    if (starts(u8, name, "APC")) return .akai;
    if (starts(u8, name, "nano")) return .korg;
    if (starts(u8, name, "X-Touch") or starts(u8, name, "PRO-") or starts(u8, name, "DeepMind")) return .behringer;
    if (starts(u8, name, "Midi Fighter")) return .djtechtools;
    if (starts(u8, name, "FaderPort")) return .presonus;
    if (starts(u8, name, "DDJ")) return .pioneer;
    if (starts(u8, name, "MiniLab")) return .arturia;
    return .symbiosis;
}

pub const items = blk: {
    @setEvalBranchQuota(100000);
    const voices = @import("xd_library").all;
    var a: [12 + voices.len + Makers.all.len + Profiles.profiles.len]Item = undefined;
    a[0] = .{ .company = .korg, .name = "minilogue xd", .target = .xd, .also = "miniloguexd midi setup controller" };
    a[1] = .{ .company = .roland, .name = "SH-4d", .target = .sh4d, .also = "sh4d rhythm tone drums audio midi setup" };
    a[2] = .{ .company = .custom, .name = "Track widget", .target = .widget, .also = "create custom hardware panel" };
    // Keep the instrument and its MIDI profiles above the bank.
    a[3] = .{ .company = .behringer, .name = "PRO-800", .target = .{ .pro800 = .factory }, .also = "pro800 factory analog widget" };
    a[4] = .{ .company = .behringer, .name = "PRO-8000", .target = .{ .pro800 = .klaine }, .also = "pro8000 klaine symbiosis nrpn layers" };
    a[5] = .{ .company = .behringer, .name = "DeepMind 12", .target = .{ .synth = .deepmind_nrpn }, .also = "deepmind12 deepmind12d nrpn cc synth editor widget" };
    a[6] = .{ .company = .korg, .name = "opsix", .target = .{ .synth = .opsix }, .also = "opsix module operators fm synth editor widget" };
    a[7] = .{ .company = .behringer, .name = "WING Rack", .target = .wing, .also = "studio consoles mixer usb daw mcu" };
    const Analog = @import("../analog_synth.zig");
    for (std.enums.values(Analog.Model), 8..) |model, i| a[i] = .{ .company = .behringer, .name = model.title(), .target = .{ .analog = model }, .also = model.words() };
    var n: usize = 12;
    for (Makers.all, 0..) |m, i| {
        a[n] = .{ .company = manufacturer(m.name), .name = if (std.mem.eql(u8, m.name, "Push")) "Push 1" else m.name, .target = .{ .surface = i }, .also = "controller surface" };
        n += 1;
    }
    for (&Profiles.profiles, 0..) |*p, i| {
        if (Analog.fromProfile(p.name) != null) continue;
        if (std.mem.eql(u8, p.name, "PRO-800") or std.mem.eql(u8, p.name, "Korg opsix")) continue;
        if (std.mem.startsWith(u8, p.name, "Roland SH-4d") or std.mem.eql(u8, p.name, "Korg minilogue xd")) continue;
        if (p.bankCount() == 0 and (std.mem.startsWith(u8, p.name, "Launch") or std.mem.startsWith(u8, p.name, "Akai") or std.mem.eql(u8, p.name, "Push"))) continue;
        const company = manufacturer(p.name);
        const prefix = company.name();
        const title = if (std.mem.startsWith(u8, p.name, prefix ++ " ")) p.name[prefix.len + 1 ..] else p.name;
        a[n] = .{ .company = company, .name = title, .target = .{ .profile = i }, .also = "instrument midi learn" };
        n += 1;
    }
    for (voices, 1..) |voice, slot| {
        a[n] = .{ .company = .korg, .name = std.fmt.comptimePrint("USR {d:0>2}   {s}", .{ slot + 1, voice.name }), .target = .{ .oscillator = slot }, .also = "minilogue xd oscillator library multi engine user logue unit" };
        n += 1;
    }
    break :blk a[0..n].*;
};

pub fn open(ui: *Ui, s: *Session, target: Target) void {
    if (ui.navigationBlocked()) return;
    switch (target) {
        .sh4d => Ui.Preferences.show(ui, s, .sh4d),
        .wing => if (ui.wants == null) {
            ui.show_wing = true;
            ui.wants = .{ .menu = &@import("../menus.zig").consoles_window };
        },
        .analog => |model| @import("analog_synth.zig").open(ui, s, model, null),
        .synth => |model| @import("synth_editor.zig").open(ui, s, model, 0),
        .pro800 => |fw| {
            ui.preferences.pro.choose(fw);
            Ui.Preferences.show(ui, s, .pro800);
        },
        .xd => Ui.Preferences.show(ui, s, .xd),
        .oscillator => |slot| {
            ui.preferences.xd_slot = slot;
            Ui.Preferences.show(ui, s, .xd);
        },
        .widget => {
            ui.visit(s, .controls);
            ui.controls_page.page = .widget;
            ui.draw(s);
        },
        .surface => |i| {
            Ui.Preferences.show(ui, s, .midi);
            Ui.Discovery.stop(ui);
            ui.discovery.open = false;
            Ui.Maker.press(ui, s, .{ .open = null }, 0, 0, false);
            if (ui.maker.open and ui.maker.port == null and i < ui.surfaces.shelf.all.items.len) {
                Ui.Maker.press(ui, s, .{ .entry = i }, 0, 0, false);
                ui.status = "Viewing a mapping. COPY makes an editable version. Assign a port in MIDI settings.";
            }
            ui.draw(s);
        },
        .profile => |i| if (i < Profiles.profiles.len) Ui.Discovery.profilePage(ui, s, &Profiles.profiles[i]),
    }
}
