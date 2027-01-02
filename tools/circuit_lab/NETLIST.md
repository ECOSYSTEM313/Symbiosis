# Import a passive RC drawing

Use [netlist.py](netlist.py) to turn a small resistor and capacitor network into an editable [Circuit Bench](../../Docs/CircuitBench.md) drawing. The converter is offline and uses the Python 3 standard library. It reads component lines as data. It never starts a simulator, follows includes or runs deck commands.

## Try the pulse circuit

Save the following as `pulse.cir`.

```text
* High-pass coupling
C1 IN OUT 100nF
R1 OUT GND 68k
.end
```

From the Symbiosis repository root, choose a free slot and an existing output folder.

```sh
python3 tools/circuit_lab/netlist.py pulse.cir --slot 3 --output-dir "$HOME/Music/Symbiosis/Proteins"
```

This creates `Bench-3.circuit.json`. Omitting `--output-dir` writes to the current directory, convenient for inspecting the JSON before putting it in the local Proteins folder. Slots run from 1 through 8. The importer refuses to replace an existing file. It exits with status 0 on success or nonzero on an error.

In **Studio → Lab → Circuit Bench**, save any drawing you want to keep. Choose **Slot 3** and press **Load**. A second press confirms replacing a nonempty drawing. The example has the same nominal parts as the built-in pulse circuit, with a high-pass corner near 23.4 Hz.

## Accepted input

- UTF-8 text up to 64 KiB. Each part takes one line with exactly four fields separated by whitespace, as in `Rload OUT 0 1Meg`. The first line counts as data. Start a title with `*`.
- Use a unique reference beginning with R or C, up to ten ASCII letters, digits, underscores or hyphens in total. Comparison ignores case.
- Node labels are case-insensitive. **IN** or **1** is the ideal voltage source, **OUT** or **2** is the high-impedance probe, and **GND** or **0** is ground. **N3** through **N9** can also be written **3** through **9**. The two terminals must differ.
- Use decimal or scientific notation with the scale and optional unit attached. Bare resistances are ohms. Bare capacitances are farads. Resistor unit spellings include `R`, `ohm`, `ohms` and `Ω`. Capacitors accept `F` for farads.
- Use `*` for a whole-line comment. The markers `;`, `$` and `//` begin comments extending to the end of a line. A single final `.end` is optional. Blank lines and comments do not enter the drawing.

| Prefix | Multiplier | Example | Bench amount |
| --- | ---: | --- | ---: |
| `meg` | 10⁶ | `1Meg` | 1,000,000 Ω |
| `k` | 10³ | `4.7kOhm` | 4,700 Ω |
| `m` | 10⁻³ | `1m` | 0.001 Ω |
| `u`, `µ`, `μ` | 10⁻⁶ | `.1uF` | 100 nF |
| `n` | 10⁻⁹ | `2.2n` | 2.2 nF |
| `p` | 10⁻¹² | `250pF` | 0.25 nF |

**Use `Meg` for mega.** The parser ignores case, so both `M` and `m` mean milli, even with a unit attached. Write `1Meg` for one megohm. In this subset a trailing `F` means farads. Femto scaling and embedded notation such as `4K7` are unsupported.

## Limits and checks

The current drawing format allows up to 16 components. Each nominal amount must be between 0.001 and 10,000,000 inclusive in **ohms or nanofarads**. The importer preserves the reference and nominal amount in an embedded part definition. Tolerance defaults to zero because this input format provides no tolerance. No measured reading, file path or comment is stored. **Reset** returns to the imported value.

The network needs ground, a path from IN to OUT that avoids ground and a reference for every group of parts. These connectivity checks precede the bench's own numerical solve. A grid layout follows file order. Expand the workspace for a full 16-part drawing. Matching pin labels define connections independently of symbol position.

Extract only the passive section from a larger schematic. Remove voltage sources, models, subcircuits, analysis directives and continuations. Expressions, executable statements, extra parameters, diodes and other device types are rejected. The dedicated diode simulation in Circuit Lab is separate from this importer.

Run the focused checks from the repository root.

```sh
python3 -B -m unittest discover -s tools/circuit_lab -p test_netlist.py -v
```
