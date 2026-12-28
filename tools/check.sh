#!/usr/bin/env bash
# Everything that can be checked without a phone: import, test suite, and the whole story played by a bot.
#   GODOT=/path/to/godot tools/check.sh           all of it
#   GODOT=/path/to/godot tools/check.sh import    only the import (slow the first time: it compresses every texture)
#   GODOT=/path/to/godot tools/check.sh play      only the tests and the bot
# Logs go to build/check/. Exits with 1 if anything fails.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
WHAT=${1:-all}
LOG=build/check
mkdir -p "$LOG"

if [ "$WHAT" != play ]; then
	echo "== import"
	rm -f "$LOG/import.log"
	python3 tools/setup_imports.py || exit 1
	"$GODOT" --headless --path . --import > "$LOG/import.log" 2>&1
	code=$?
	if [ $code != 0 ] || grep -nE "SCRIPT ERROR|Parse Error|Failed loading resource|SHADER ERROR|Error importing" "$LOG/import.log"; then
		tail -20 "$LOG/import.log"
		echo "IMPORT FAILED (exit $code)"; exit 1
	fi
	echo "import fine"
	[ "$WHAT" = import ] && exit 0
fi

# None of these depends on another, so they run side by side.
bad=0
rm -f "$LOG"/tests.log "$LOG"/story_*.log
"$GODOT" --headless --path . --script res://tests/run_tests.gd > "$LOG/tests.log" 2>&1 &
suite=$!
declare -A part
for leg in "wake to_io" "to_io to_titan" "to_titan free"; do
	set -- $leg
	"$GODOT" --headless --path . res://src/dev/autoplay.tscn -- from=$1 to=$2 > "$LOG/story_$1.log" 2>&1 &
	part[$1]=$!
done

wait $suite || bad=1
echo "== test suite"
grep -E "^ *(FAIL|not ok)|FAILED|^TESTS" "$LOG/tests.log"
grep -q "^TESTS OK" "$LOG/tests.log" || bad=1
for p in wake to_io to_titan; do
	wait ${part[$p]} || bad=1
	echo "== story from $p"
	grep -E "STUCK|^RESULT" "$LOG/story_$p.log"
	grep -q "^RESULT OK" "$LOG/story_$p.log" || bad=1
done
if grep -nE "SCRIPT ERROR|USER ERROR" "$LOG"/tests.log "$LOG"/story_*.log; then
	bad=1
fi
if [ $bad = 0 ]; then echo "ALL CHECKS PASSED"; else echo "CHECKS FAILED: see $LOG"; fi
exit $bad
