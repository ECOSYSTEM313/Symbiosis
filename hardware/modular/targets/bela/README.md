# Bela and Pepper

Create a C++ project in the Bela IDE. Replace its `render.cpp` and add
`sym_device.h` alongside it. Enable eight analog inputs on Pepper. Run the
project on the board with the output level low.

- The first four analog channels follow `sym_control_names` in the header.
  Pepper's pots set levels and attenuate plugged CV. Missing analog channels
  use the exported defaults.
- A voice reads pitch on analog input 5 (zero-based channel 4) and gate on
  input 6. Turn up pot 6 to audition a held note. The code assumes Pepper's
  0–10 V range, maps 0 V to 55 Hz, doubles per volt up to seven octaves and
  opens the gate at 2 V, closing below 1 V. Without those channels it uses
  220 Hz and a held gate. A bare Bela needs a suitable input front end.
- Effects process the main stereo audio pair. The callback supports planar
  and interleaved buffers, independent analog and audio frame counts, and
  mono output.

See [Pepper's panel guide](https://learn.bela.io/products/modular/pepper/).
The callback was checked against [Bela](https://github.com/BelaPlatform/Bela/tree/fb362a543281f579b44f71af797e9422d7401163)
at the indicated revision with simulated buffers. Check the project against
an existing SDK locally with the following command. Use the Bela IDE for a
runnable board build.

```sh
c++ -std=c++17 -I/path/to/Bela/include -fsyntax-only render.cpp
```

The desktop test compared 5,760 stereo frames per device to the generated
Glass Reed, Tide Pool and Barnacle DSP. Separate routing checks covered
mono, stereo, additional channels, interleaved and planar samples and
half-rate analog reads. No board image or on-device timings are included.
The [Bela software notice](https://github.com/BelaPlatform/Bela/blob/fb362a543281f579b44f71af797e9422d7401163/LICENSE)
lists LGPL 3.0 for its software. The exported files use the SDK installed
on your board.
