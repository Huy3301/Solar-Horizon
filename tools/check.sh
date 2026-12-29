#!/usr/bin/env bash
# Everything that can be checked without a phone: import, test suite, and the whole story played by two bots.
#   GODOT=/path/to/godot tools/check.sh             all of it
#   GODOT=/path/to/godot tools/check.sh import      only the import (slow the first time: it compresses every texture)
#   GODOT=/path/to/godot tools/check.sh play [n]    only the tests and the bots; n picks what the restless one is up to
# Logs go to build/check/. Exits with 1 if anything fails.
set -uo pipefail
cd "$(dirname "$0")/.."
export GODOT=${GODOT:-godot}
WHAT=${1:-all}
LOG=build/check
BOT="res://src/dev/autoplay.tscn --"

if [ "$WHAT" = job ]; then              # used below: job <name> <what to run>
	name=$2; shift 2
	"$GODOT" --headless --path . "$@" > "$LOG/$name.log" 2>&1
	echo "exit code $?" >> "$LOG/$name.log"
	exit 0
fi
command -v "$GODOT" >/dev/null || { echo "Godot is not there: $GODOT. Name the 4.7.2 editor in GODOT."; exit 1; }
mkdir -p "$LOG"

if [ "$WHAT" != play ]; then
	echo "== import"
	rm -f "$LOG/import.log"
	python3 tools/setup_imports.py || exit 1
	# Every model goes through a script, and Godot does not notice when that has changed. It looks again
	# when the check sums of the models and its own list of files are gone.
	old=0
	for f in .godot/imported/*.glb-*.md5; do
		if [ src/dev/model_import.gd -nt "$f" ]; then rm -f "$f"; old=1; fi
	done
	[ $old = 1 ] && rm -f .godot/editor/filesystem_cache*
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
n=${2:-1}
rm -f "$LOG"/tests.log "$LOG"/touch.log "$LOG"/story*.log "$LOG"/restless*.log
xargs -L 1 -P "$(getconf _NPROCESSORS_ONLN)" tools/check.sh job <<JOBS
tests --script res://tests/run_tests.gd
touch --fixed-fps 60 res://src/dev/touchtest.tscn
story_1 $BOT from=wake to=to_io
story_2 $BOT from=to_io to=to_titan
story_3 $BOT from=to_titan to=free
restless_1 $BOT from=wake to=to_mars restless=$n
restless_2 $BOT from=to_mars to=to_io restless=$n
restless_3 $BOT from=to_io to=to_europa restless=$n
restless_4 $BOT from=to_europa to=to_titan restless=$n
restless_5 $BOT from=to_titan to=free restless=$n
JOBS

bad=0
echo "== test suite"
grep -E "^ *(FAIL|not ok)|FAILED|^TESTS" "$LOG/tests.log"
grep -q "^TESTS OK" "$LOG/tests.log" && grep -q "^exit code 0" "$LOG/tests.log" || bad=1
echo "== fingers"
grep -oE "(FAIL|DONE) .*" "$LOG/touch.log"
grep -qE "DONE .* 0 failed" "$LOG/touch.log" && grep -q "^exit code 0" "$LOG/touch.log" || bad=1
for who in story restless; do
	echo "== $who bot"
	for f in "$LOG/$who"_*.log; do
		grep -E "STUCK" "$f"
		if grep -q "^RESULT OK" "$f" && grep -q "^exit code 0" "$f"; then
			echo "$(basename "$f" .log): $(grep "^total" "$f")"
		else
			echo "$(basename "$f" .log): FAILED"; bad=1
		fi
	done
done
if grep -nE "SCRIPT ERROR|USER ERROR|leaked at exit|still in use at exit" "$LOG"/tests.log "$LOG"/touch.log "$LOG"/story_*.log "$LOG"/restless_*.log; then
	bad=1
fi
if [ $bad = 0 ]; then echo "ALL CHECKS PASSED"; else echo "CHECKS FAILED: see $LOG"; fi
exit $bad
