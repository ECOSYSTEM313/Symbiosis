# Rack and MetaModule

Use the included panel and source for either build. Each Protein title maps to a plugin slug. Use a distinct title when installing two variants.

* For VCV Rack 2, install the Rack SDK and its build prerequisites. Run `make RACK_DIR=/absolute/path/to/Rack-SDK dist`. Find the .vcvplugin package in dist.
* For 4ms MetaModule, clone `4ms/metamodule-plugin-sdk` recursively. Use an SDK-supported Arm GNU toolchain. Run `cmake -S . -B mm -DMETAMODULE_SDK=/absolute/path/to/metamodule-plugin-sdk -DTOOLCHAIN_BASE_DIR=/absolute/path/to/arm-none-eabi/bin` followed by `cmake --build mm`. The .mmplugin is in mm/dist.

The panel uses a monophonic V/oct pitch input with middle C at zero. An unplugged gate holds an oscillator open. Effects accept a stereo pair with the left input normalled to the right. Full scale is ±5 V in the Rack simulation. Knobs travel from 0 to 1. The underlying ranges are in panel.json. Audio and pitch jacks only affect blocks the Protein actually uses.
