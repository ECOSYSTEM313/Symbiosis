//! Studio GUI Builder for custom devices, Proteins, and FX chains.
//! Allows assigning custom per-device or per-chain visual skins (knob style,
//! faceplate, accent color, and panel badge) while inheriting session Era/Colorway
//! defaults whenever an override is not set.
const std = @import("std");
const Palette = @import("palette.zig");
const Knobs = @import("knobs.zig");
const Faders = @import("faders.zig");
const Meters = @import("meters.zig");

pub const DeviceSkin = struct {
    /// Module ID (0 = unused slot).
    module_id: u32 = 0,
    knob: ?Knobs.KnobStyle = null,
    faceplate: ?Palette.Faceplate = null,
    colorway: ?Palette.Colorway = null,
    era: ?Palette.Era = null,
};

pub const ChainSkin = struct {
    /// Track or group ID (0 = unused slot).
    track_id: u32 = 0,
    era: ?Palette.Era = null,
    colorway: ?Palette.Colorway = null,
    knob: ?Knobs.KnobStyle = null,
    fader: ?Faders.FaderStyle = null,
    meter: ?Meters.MeterStyle = null,
};

/// Holds custom per-device and per-chain GUI overrides for the active studio session.
pub const StudioBuilder = struct {
    pub const max_devices = 64;
    pub const max_chains = 32;

    devices: [max_devices]DeviceSkin = @splat(.{}),
    chains: [max_chains]ChainSkin = @splat(.{}),

    pub fn setDevice(b: *StudioBuilder, skin: DeviceSkin) void {
        if (skin.module_id == 0) return;
        for (&b.devices) |*slot| if (slot.module_id == skin.module_id) {
            slot.* = skin;
            return;
        };
        for (&b.devices) |*slot| if (slot.module_id == 0) {
            slot.* = skin;
            return;
        };
    }

    pub fn deviceOf(b: *const StudioBuilder, module_id: u32) ?*const DeviceSkin {
        if (module_id == 0) return null;
        for (&b.devices) |*slot| if (slot.module_id == module_id) return slot;
        return null;
    }

    pub fn clearDevice(b: *StudioBuilder, module_id: u32) void {
        for (&b.devices) |*slot| if (slot.module_id == module_id) {
            slot.* = .{};
        };
    }

    pub fn setChain(b: *StudioBuilder, skin: ChainSkin) void {
        if (skin.track_id == 0) return;
        for (&b.chains) |*slot| if (slot.track_id == skin.track_id) {
            slot.* = skin;
            return;
        };
        for (&b.chains) |*slot| if (slot.track_id == 0) {
            slot.* = skin;
            return;
        };
    }

    pub fn chainOf(b: *const StudioBuilder, track_id: u32) ?*const ChainSkin {
        if (track_id == 0) return null;
        for (&b.chains) |*slot| if (slot.track_id == track_id) return slot;
        return null;
    }

    pub fn clearAll(b: *StudioBuilder) void {
        b.devices = @splat(.{});
        b.chains = @splat(.{});
    }
};
