#!/bin/sh
# Compare the working tree with an earlier mixer and event queue.
# For example, tools/bench_rack.sh HEAD^
set -eu
cd "$(dirname "$0")/.."
base=$(git rev-parse --verify --end-of-options "${1:-HEAD}^{commit}")
work=$(mktemp -d "${TMPDIR:-/tmp}/symbiosis-rack.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

# Use the same imports, compiler options and harness for both versions.
cp build.zig build.zig.zon "$work"
cp -R src "$work/"
ln -s "$PWD/tests" "$work/tests"
cp tools/bench_rack.zig "$work/src/main.zig"
for file in strip ring; do
    git show "$base:src/rack/$file.zig" > "$work/src/rack/old_$file.zig"
done
printf 'Baseline %s vs working tree, ReleaseSafe\n' "$base"
cd "$work"
zig build run -Doptimize=ReleaseSafe
