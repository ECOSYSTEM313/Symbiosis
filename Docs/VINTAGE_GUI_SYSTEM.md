# Symbiosis Modular Vintage & Modern GUI System

**Location:** [`src/app/ui/theme/`](../src/app/ui/theme)

This document summarizes the visual research behind vintage audio hardware controls and documents Symbiosis's modular GUI theming & custom device/chain skinning system.

---

## 1. Vintage Hardware Control Research

Classic studio equipment communicates signal flow, headroom, and tactile precision through physical geometry, surface materials, and lighting:

| Era | Iconic Reference Hardware | Chassis & Faceplate | Knobs & Pointers | Faders | Meters |
| --- | --- | --- | --- | --- | --- |
| **1960s** | Abbey Road REDD / EMI TG, Pultec EQP-1A, Fairchild 670, Universal Audio 1176 | Warm charcoal/olive bakelite, cream enamel, brass collars | Fluted Bakelite skirts (`bakelite_60s`), tapered Chicken-Head selectors (`chicken_head`) with ivory indicator lines | Heavy sculpted Bakelite wedges (`bakelite_60s`) | Backlit warm ivory/amber moving-coil **Analog VU** meters (`vu_60s`) |
| **1970s** | Neve 1073/8078, API 2488, Moog Modular, Penny & Giles | Slate-blue steel, brushed aluminum, oiled walnut side cheeks | Silver-capped **Marconi** fluted dials (`marconi_70s`) with radial scale ticks; wide knurled **Moog Skirt** knobs (`moog_skirt`) | Curved chrome **Penny & Giles** saddle faders (`chrome_70s`) with fluted grips & glowing inlay | High-density neon-orange **Gas-Plasma** bar meters (`plasma_70s`) |
| **1980s** | SSL 4000E/G, Lexicon 480L, Roland Juno/SDE-3000, Eventide H3000 | Deep matte graphite/midnight aluminum, cyan & magenta screen-print | Color-coded domed matte **SSL Caps** (`ssl_80s`) surrounded by bright LED value rings | Matte slate contoured **SSL** fader caps (`ssl_80s`) with neon center line | Green/Yellow/Red segmented **LED Ladders** (`led_80s`) with peak clip lamps |
| **Modern** | Symbiosis Native Studio | High-contrast dark slate, hairline bezels | Clean radial **Modern Arc** dials (`modern_arc`) | Precision **Modern Flat** faders (`modern_flat`) | Smooth continuous **Modern Bar** meters (`modern_bar`) |

---

## 2. Modular Architecture (`src/app/ui/theme/`)

Every visual element is cleanly separated into composable Zig modules rendering through Symbiosis's GPU/CPU-shared `Screen` primitives (`disc`, `line`, `rect`, `fine`, `tint`, `glow`, `knob`):

- **[`palette.zig`](../src/app/ui/theme/palette.zig):** Semantic color token generator combining `Era` (`60s`, `70s`, `80s`, `Modern`) × `Colorway` (`Studio`, `Walnut`, `Neve Blue`, `Emerald`, `Crimson`, `Amber`, `Neon`, `Mono`) × `Faceplate` (`Chassis`, `Brushed`, `Cream`, `Walnut`, `Midnight`).
- **[`knobs.zig`](../src/app/ui/theme/knobs.zig):** 6 hardware knob renderers (`bakelite_60s`, `marconi_70s`, `moog_skirt`, `ssl_80s`, `chicken_head`, `modern_arc`).
- **[`faders.zig`](../src/app/ui/theme/faders.zig):** 4 large-format console fader cap renderers (`bakelite_60s`, `chrome_70s`, `ssl_80s`, `modern_flat`).
- **[`meters.zig`](../src/app/ui/theme/meters.zig):** 4 vertical strip & analog bridge meter renderers (`vu_60s`, `plasma_70s`, `led_80s`, `modern_bar`).
- **[`studio_builder.zig`](../src/app/ui/theme/studio_builder.zig):** `StudioBuilder` registry holding up to 64 per-device skins (`DeviceSkin`) and 32 per-chain/track skins (`ChainSkin`) so custom devices, Proteins, and FX chains can carry their own custom look-and-feel while inheriting session defaults for unset attributes.
- **[`root.zig`](../src/app/ui/theme/root.zig):** Unified `Look` struct stored on `Ui` (`ui.look`) with one-click `applyEra()`, `cycleColorway()`, `cycleKnob()`, `cycleFader()`, `cycleMeter()`, and `colorsForDevice(module_id)`.

---

## 3. Session-Wide Switching & Custom Device Skinning

- **One-Click Era & Colorway Switching:** The detached Mixer Window header includes live **`60s` / `70s` / `80s` / `MOD`** buttons plus a **`Colorway`** cycler button. Clicking any era switches knobs, faders, meters, and faceplates across the session immediately.
- **Per-Device & Chain Overrides (`StudioBuilder`):**
  ```zig
  ui.look.studio.setDevice(.{
      .module_id = module.id,
      .era = .era_60s,
      .knob = .chicken_head,
      .colorway = .amber,
      .faceplate = .cream,
  });
  ```
  `panel.zig` automatically resolves `ui.look.drawKnob(&ui.screen, m.id, ...)` so custom devices, Proteins, and rack modules render with their assigned hardware knobs and colors while all other devices follow the session's active Era and Colorway.
