class_name Meridian
extends RefCounted
## One traffic relay, first on the wreck, then aboard Horizon, then in Flight Control.
## Its whereabouts and the condition of the hatch are derived from the same saved stage.

enum Stage { UNASSIGNED, SEARCH, IDENTIFIED, OPEN, ABOARD, INSTALLED }

const CUT_SECONDS := 3.0

var stage := Stage.UNASSIGNED
var cut_seconds := 0.0

func accept() -> bool:
	if stage != Stage.UNASSIGNED:
		return false
	stage = Stage.SEARCH
	return true

func identify() -> bool:
	if stage != Stage.SEARCH:
		return false
	stage = Stage.IDENTIFIED
	return true

## The cutter interlock rejects the pressurised side. Releasing the trigger keeps the groove.
func cut(vented: bool, dt: float) -> bool:
	if stage != Stage.IDENTIFIED or not vented or dt <= 0.0 or not is_finite(dt):
		return false
	cut_seconds = minf(cut_seconds + dt, CUT_SECONDS)
	if cut_seconds < CUT_SECONDS:
		return false
	stage = Stage.OPEN
	return true

func recover() -> bool:
	if stage != Stage.OPEN:
		return false
	stage = Stage.ABOARD
	return true

func install() -> bool:
	if stage != Stage.ABOARD:
		return false
	stage = Stage.INSTALLED
	return true

func record() -> Dictionary:
	return {"stage": Stage.keys()[stage], "cut": cut_seconds}

func restore(value: Variant) -> void:
	stage = Stage.UNASSIGNED
	cut_seconds = 0.0
	if not value is Dictionary:
		return
	var key := str(value.get("stage", ""))
	if not Stage.has(key):
		return
	stage = Stage[key]
	if stage >= Stage.OPEN:
		cut_seconds = CUT_SECONDS
	elif stage == Stage.IDENTIFIED:
		var seconds: Variant = value.get("cut", 0.0)
		if (seconds is int or seconds is float) and is_finite(seconds):
			cut_seconds = clampf(seconds, 0.0, CUT_SECONDS)
