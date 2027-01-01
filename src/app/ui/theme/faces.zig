//! How the clips and the caps of the session are filled. All colors that come in are
//! dyed already, so this is drawn bare.
const Screen = @import("../../screen.zig");
const Ink = @import("../../ink.zig");

pub const Face = enum {
    /// Flat and light in the color of the track.
    solid,
    /// Dark, with a tint of the color. The clips draw this by themselves.
    tinted,
    /// The full color of the track.
    block,
    /// Two shades with a shine on top.
    candy,
    /// A dark pane with a lit upper part.
    glass,
    /// Nearly nothing but an outline in the color.
    wire,
    /// A quiet face with a broad bar of color at its start.
    stripe,
    /// Stepping down from light to the color.
    fade,
    /// The session lights the perimeter, launch symbol and name.
    outline,

    // Existing songs and skins still store the matte finish as "solid".
    pub const names = [_][]const u8{ "Matte", "Tinted", "Block", "Candy", "Glass", "Wire", "Stripe", "Fade", "Outline" };
};
/// What stands on a face, in every skin.
pub const black = 0x08090c;
pub const white = 0xffffff;

/// Black or white, whichever is read better.
pub fn on(fill: u32) u32 {
    return if (Ink.contrast(fill, black) >= Ink.contrast(fill, white)) black else white;
}
/// `lift` runs from 0 to 8 and says how much it stands out, `under` is the panel and
/// `text` the color of titles. What comes back is for what is written on it.
pub fn paint(g: *Screen, f: Face, x: i32, y: i32, w: i32, h: i32, color: u32, lift: u32, under: u32, text: u32) u32 {
    const light = Screen.mix(color, white, lift, 8);
    switch (f) {
        // The session handles Outline itself. Fader caps and timeline
        // headers keep their existing contrast and fill.
        .solid, .tinted, .outline => {
            g.rect(x, y, w, h, light);
            return on(light);
        },
        .block => {
            const fill = Screen.mix(color, white, lift / 2, 8);
            g.rect(x, y, w, h, fill);
            return on(fill);
        },
        .candy => {
            const half = @divTrunc(h, 2);
            g.rect(x, y, w, half, Screen.mix(light, white, 2, 8));
            g.rect(x, y + half, w, h - half, light);
            g.rect(x + 1, y + 1, w - 2, 1, Screen.mix(light, white, 5, 8));
            return on(light);
        },
        .glass => {
            const fill = Screen.mix(color, black, 6 - lift / 2, 8);
            g.rect(x, y, w, h, fill);
            g.rect(x, y, w, @divTrunc(h, 3), Screen.mix(fill, white, 1, 8));
            g.rect(x, y, w, 1, Screen.mix(color, white, 3, 8));
            return on(fill);
        },
        .wire => {
            const fill = Screen.mix(under, color, lift, 24);
            g.rect(x, y, w, h, fill);
            g.frame(x, y, w, h, color);
            return if (Ink.contrast(color, fill) >= 4.5) color else text;
        },
        .stripe => {
            const fill = Screen.mix(under, color, lift, 20);
            g.rect(x, y, w, h, fill);
            g.rect(x, y, @min(4, w), h, color);
            return if (Ink.contrast(text, fill) >= 4.5) text else on(fill);
        },
        .fade => {
            const steps = 6;
            var i: i32 = 0;
            while (i < steps) : (i += 1) {
                const top = y + @divTrunc(h * i, steps);
                const low = y + @divTrunc(h * (i + 1), steps);
                g.rect(x, top, w, low - top, Screen.mix(light, color, @intCast(i), steps - 1));
            }
            return on(Screen.mix(light, color, 1, 2));
        },
    }
}
