# Symbiosis FM-1 Community sources

The seven editable source folders in `Projects/` correspond to the supplied browser and RemoteFM1 builds. They contain the application, startup patch, synthesis code, build configuration and licenses. The local development builds carry a project URL in their manifests. Their exact source is included here. This is an independent community project.

| Component | License and source |
| --- | --- |
| Symbiosis instrument adapter, panel, Pulsar 8 and tools | [AGPL-3.0-or-later](../LICENSE), Symbiosis contributors. The board project instructions live in [hardware/fm1](../hardware/fm1/README.md). |
| Felucca engines | [MIT](../src/fm1/felucca/LICENSE), © 2026 Leo Kuroshita (@kurogedelic), Hügelton Instruments. Adapted from [Felucca-Engines 9a304aa](https://github.com/hugelton/Felucca-Engines/tree/9a304aac5b2c29b14f38b8c7777f2dea5531bb92). The [community importer](../tools/fm1-community/README.md), generated core and individual source exports are included. |
| fm1-base simulator and interface | [MPL-2.0](fm1-base/LICENSE), [fm1-base 7bc43d4](https://github.com/tidelands/fm1-base/tree/7bc43d485ee4bc3e2735f05beab88d5e897e4940). See the included [credits](fm1-base/CREDITS.md), [notices](fm1-base/NOTICE) and [licensing guide](fm1-base/LICENSING.md). |
| felucca-bsp | [MPL-2.0](fm1-base/bsp/LICENSE), [felucca-bsp e2b245b](https://github.com/hugelton/felucca-bsp/tree/e2b245b032017b5978aca1dcdffe2be7933d0f48). Device-only board support is outside the preview. |
| Display and web fonts | SIL OFL 1.1 for [Terminus](fm1-base/assets/fonts/Terminus-LICENSE.txt) by Dimitar Toshkov Zhekov and [Barlow](fm1-base/web/fonts/OFL.txt) by The Barlow Project Authors. |
| WebAssembly toolchain | [Zig 0.17.1](https://ziglang.org/download/) with [its license](zig/LICENSE) and the included [WASI libc notices](zig/wasi/LICENSE). |

The bundled fm1-base subset contains unmodified sources for the host, web and RemoteFM1 targets. Rebuild those targets using the commands in `Read me.txt`. The browser uses the base emulator and this project's launcher and selection page. The software targets do not link the hardware SDK or the vendor radio libraries. A full board build needs the external tools listed in the board guide.

Check the project URL, licensing, credits and source availability when publishing modifications. The folders here are development exports. They have not been verified on hardware.

Each `web/<instrument>/index.html` keeps its MPL-2.0 notice. The Symbiosis edits add navigation and colors and select the system reader. The original emulator source is under `Sources/fm1-base/web/emu`.
