# Rack and MetaModule

Use the included panel and source for either build. Each Protein title maps to a plugin slug. Use a distinct title when installing two variants.

Glass Reed, Barnacle and Moth were packaged using [Rack SDK](https://vcvrack.com/manual/PluginDevelopmentTutorial) 2.6.6 on Apple silicon and [MetaModule SDK 2.4](https://github.com/4ms/metamodule-plugin-sdk/tree/71d0140ceeea8f676628dd220ad71561f4a0d3db) with Arm GNU 12.3.Rel1. Run-time testing in the two hosts is still pending.

The example metadata identifies Symbiosis and its MIT templates. Before publishing, set the correct author, license, version and brand for your device in `plugin.json`. Keep the template notice. Review [Rack's license](https://vcvrack.com/manual/License) and the [4ms license and exception](https://github.com/4ms/metamodule-plugin-sdk/blob/71d0140ceeea8f676628dd220ad71561f4a0d3db/LICENSE.md) for your intended distribution.

* For VCV Rack 2, install the Rack SDK and its build prerequisites. Run `make RACK_DIR=/absolute/path/to/Rack-SDK dist`. Find the .vcvplugin package in dist.
* For 4ms MetaModule, clone `4ms/metamodule-plugin-sdk` recursively. Use an SDK-supported Arm GNU toolchain. Run `cmake -S . -B mm -DMETAMODULE_SDK=/absolute/path/to/metamodule-plugin-sdk -DTOOLCHAIN_BASE_DIR=/absolute/path/to/arm-none-eabi/bin` followed by `cmake --build mm`. The .mmplugin is in mm/dist.

The panel uses a monophonic V/oct pitch input with middle C at zero. An unplugged gate holds an oscillator open. Effects accept a stereo pair with the left input normalled to the right. Full scale is ±5 V in the Rack simulation. Knobs travel from 0 to 1. The underlying ranges are in panel.json. Audio and pitch jacks only affect blocks the Protein actually uses.
