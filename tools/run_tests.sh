#!/bin/sh
# Runs the test suite in three parts (each a separate Godot run, so neither takes too long) and
# adds up the results. Usage: tools/run_tests.sh [path to godot]
# Exit code: the number of failed checks.
GODOT="${1:-godot}"
cd "$(dirname "$0")/.." || exit 1
failed=0
for part in 1/3 2/3 3/3; do
	"$GODOT" --headless --path . res://tests/run_tests.tscn -- "part=$part"
	failed=$((failed + $?))
done
echo "all parts: $failed failed"
exit "$failed"
