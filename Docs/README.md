# ECODAW documentation

| Task | Start here |
| --- | --- |
| Learn the app | [User manual](USER_MANUAL.md) · [Detailed controls](GUIDE.md) |
| Find an instrument or effect | [Device reference](DEVICE_REFERENCE.md) · [Poly](PolyPanels.md) · [Rack](RackPanels.md) · [Effects](EffectPanels.md) |
| Prepare a show | [Stage](STAGE.md) · [Controllers](CONTROLLER_PROFILES.md) · [Tablets](TABLETS.md) |
| Develop devices | [Circuit bench](CircuitBench.md) · [Panel design](VINTAGE_GUI_SYSTEM.md) · [Naming](NativeNames.md) |
| Verify a release | [Release procedure](RELEASE.md) · [Beta checks](BETA_CHECKS.md) · [Readiness](READINESS.md) |
| Plan changes | [Roadmap](DAW_FEATURE_COMPLETENESS.md) · [Workflow review](DAW_REVIEW.md) · [Research library](research/README.md) |

## Updating the docs

Describe the workflow in the manual and put control details in the guide or device reference. Link to the full panel in its gallery. Add a reproducible check to the beta checklist when a workflow changes. Run `python3 tools/check_panels.py` from the repository root after changing links.

Keep experiments in [research](research/README.md). Record the build and test conditions with measurements. The [December architecture review](archive/neon_review.md) and [README draft audit](archive/README_AUDIT.md) describe earlier versions.

## Local builds

Use `zig-out/` for generated packages and captures. Save original sessions, recordings and hardware measurements outside the build tree. The local `.zig-cache/` can be regenerated after stopping builds. Check launcher scripts before retiring a custom build prefix. Some CL1 demos open their own app bundles.
