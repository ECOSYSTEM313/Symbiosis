# Symbiosis Tracker tools

On macOS, open Terminal in the extracted **Symbiosis Tracker Tools** folder. The two universal command-line tools work locally with your files. Neither contacts or flashes your Tracker. Back up the SD card, then inspect copies of the files you want to work with.

| Tool | Purpose |
| --- | --- |
| `./symbiosis-pattern` | Inspect Tracker pattern files, check a group for structural damage or export step values to a spreadsheet. |
| `./sym-pti` | Create a Tracker sample instrument or a numbered bank from WAV recordings, inspect an instrument or extract its PCM. |

Run each tool with `--help` to see the available commands. See the [pattern guide](hardware/tracker/PATTERNS.md) and [sample instrument guide](hardware/tracker-instrument/README.md). The sample instrument examples run from the extracted folder when using the included binary.

The `hardware` directory includes the Zig source. On macOS with Zig 0.17.1, Python 3.9+ and Xcode command line tools, run `python3 hardware/tracker/package.py` to test and rebuild the archive. The binaries are signed ad hoc for local use. These tools are independent of Polyend. There is no factory content, full project conversion or firmware image in this package.
