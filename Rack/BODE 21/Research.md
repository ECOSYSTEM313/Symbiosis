# BODE 21 design notes

The supplied Electronotes, Harald Bode and DIE Systems notes were design inputs. The advertised standalone Zig suites were absent from the working tree. The implementation uses the native Symbiosis rack, with its existing voice allocator, modulation inputs and project serialization. The names and control ranges describe this implementation. The supplied historical attributions and issue numbers have not all been independently verified.

## Additional DIY research

- [Elby Designs CGS57](https://www.elby-designs.com/webtek/cgs/cgs/cgs57/cgs57_bintic.html) describes paired capacitor banks, a divider and an excitation path. Carousel retains sixteen charges. On a switch tick only the address changes. While selected, a pair follows the input through two leaky integration steps. A sync edge resets the address and clock phase, preserving capacitor memory. This is an approximation of commutated storage.
- [Nonlinearcircuits Triple Sloth](https://www.nonlinearcircuits.com/modules/p/triple-sloth) suggested slow motion with related but distinct CV outputs. Murmur uses one bounded Lorenz system with X, Y and Z outputs. The implementation differs from the hardware's three individual chaotic circuits.
- [Nonlinearcircuits Neuron and Difference Rectifier](https://www.nonlinearcircuits.com/blog/2012/11/neuron-difference-rectifier-pcbs.html) suggested a way to steer two parameters in opposite directions. Divide computes a weighted signed sum and passes positive and negative magnitudes to separate outputs. In Choir it combines two Murmur coordinates. Try Plus on a phaser and Minus on the vocoder shift.
- [Nonlinearcircuits Cellular Automata](https://www.nonlinearcircuits.com/modules/p/cellular-automata) is a promising follow-up. A seeded bank of gates could clock individual Canon or Latch modules, with the neighborhood pattern stored in each preset. This is a research candidate outside the 21 shipped modules.

## DSP

[Shared spectral core](../../src/rack/devices/bode21/spectral.zig) · [Voice and control circuits](../../src/rack/devices/bode21/dsp.zig) · [Descriptors](../../src/rack/devices/bode21/modules.zig) · [Wiring](../../src/rack/devices/bode21/patch.zig)

Prism and Voiceprint process four groups of four double-precision Zig vector lanes. Each band uses a trapezoidal state-variable loop. For center frequency f, sample rate F and quality factor Q, let g = tan(πf/F), r = 1/Q. With old integrator states u and v, compute b = (u + g(x − v))/(1 + g(g + r)) and l = v + gb. Update the states to 2b − u and 2l − v. The band output is rb. The center frequencies clamp to 45 percent of the sample rate. Coefficients are cached until the rate or Q changes.

The vocoder rectifies each analysis band, follows its level with separate attack and release coefficients, and applies the selected envelope to each carrier band. The implementation needs no FFT frame or lookahead. Filter phase, envelope response, the host and audio hardware still contribute timing effects. No end-to-end latency or polyphony benchmark is claimed. Fixed-size lane state is created before rendering.

Dome uses two interleaved six-stage all-pass chains, followed by quadrature multiplication and summation. This is a frequency shift in hertz. It can move each harmonic by the same number of hertz. Spiral instead overlaps four moving all-pass networks with raised-cosine weights. The weights fade each branch at the end of its sweep.

## Verification

The [rack tests](../../src/rack/devices/cabinet_tests.zig) exercise cabinet and chain recall, panel hit targets, saved panel playback and signal properties. Run the app tests with `WRITE_BODE=1` to regenerate the BODE projects, chains and premade examples.

- A 115 Hz analysis signal and a 2740 Hz carrier exercise the 2 → 11 route with other destinations muted. The sum of absolute output samples exceeded the mismatched mapping by more than 20 times at 32, 48 and 96 kHz. The test also checks that freezing holds all envelopes and zeroing all routes silences the wet output.
- At 48 kHz a 1 kHz sine translated upward by 100 Hz gave approximately 40.8 dB rejection of the 900 Hz image, measured by sine and cosine correlation over 4800 samples after a 4800-sample warm-up. This is a single operating point.
- The register test verifies shift order, exponential droop, simultaneous reset and clock priority. The switch test verifies that a sync edge preserves the charge in an unselected cell.
