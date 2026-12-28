class_name Phone
## Things only Android can do. Everywhere else these calls do nothing.

static var _claimed := false

## Keeps the Back swipe away from thumbs that start at the edge of the screen. Android allows a game the whole edge
## while the system bars are hidden. A swipe from the top or the bottom brings the bars out, and then Back works again.
static func claim_edges(on: bool) -> void:
	if on == _claimed:
		return
	_claimed = on
	if not Engine.has_singleton("AndroidRuntime"):
		return
	var version: Object = JavaClassWrapper.wrap("android.os.Build$VERSION")
	if version == null or int(version.get("SDK_INT")) < 29:
		return
	var rt := Engine.get_singleton("AndroidRuntime")
	var activity: Object = rt.call("getActivity")
	if activity == null:
		return
	var set_it := func() -> void:
		var view: Object = activity.call("findViewById", 0x01020002)       # android.R.id.content
		var list: Object = JavaClassWrapper.wrap("java.util.ArrayList").call("ArrayList")
		if view == null or list == null:
			return
		if on:
			list.call("add", JavaClassWrapper.wrap("android.graphics.Rect").call("Rect", 0, 0, 20000, 20000))
		view.call("setSystemGestureExclusionRects", list)
	activity.call("runOnUiThread", rt.call("createRunnableFromGodotCallable", set_it))
