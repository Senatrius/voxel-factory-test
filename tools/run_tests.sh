#!/bin/sh
# Runs the test suite in two parts (each a separate Godot run, so neither takes too long) and
# adds up the results. Usage: tools/run_tests.sh [path to godot]
# Exit code: the number of failed checks.
GODOT="${1:-godot}"
cd "$(dirname "$0")/.." || exit 1
failed=0
for part in 1/2 2/2; do
	"$GODOT" --headless --path . res://tests/run_tests.tscn -- "part=$part"
	failed=$((failed + $?))
done
echo "both parts: $failed failed"
exit "$failed"
