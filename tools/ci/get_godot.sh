#!/usr/bin/env bash
# Downloads the Godot editor to $GODOT. With "templates" also the Android export template, and tells
# the editor where the Android SDK ($ANDROID_HOME) and the JDK ($JAVA_HOME) are.
set -euo pipefail
V=${GODOT_VERSION:-4.7.2-stable}
SITE=https://github.com/godotengine/godot/releases/download/$V
mkdir -p "$(dirname "$GODOT")"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
if [ ! -x "$GODOT" ]; then
	curl -fsSL --retry 4 -o "$TMP/godot.zip" "$SITE/Godot_v${V}_linux.x86_64.zip"
	unzip -q "$TMP/godot.zip" -d "$TMP"
	mv "$TMP/Godot_v${V}_linux.x86_64" "$GODOT"
	chmod +x "$GODOT"
fi
"$GODOT" --version
if [ "${1:-}" = templates ]; then
	DIR=${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/${V/-/.}
	if [ ! -f "$DIR/android_release.apk" ]; then
		mkdir -p "$DIR"
		curl -fsSL --retry 4 -o "$TMP/templates.tpz" "$SITE/Godot_v${V}_export_templates.tpz"
		unzip -q -j -o "$TMP/templates.tpz" templates/android_release.apk templates/android_debug.apk templates/version.txt -d "$DIR"
	fi
	CONF=${XDG_CONFIG_HOME:-$HOME/.config}/godot
	mkdir -p "$CONF"
	F=$CONF/editor_settings-$(echo "$V" | cut -d. -f1,2).tres
	if [ ! -f "$F" ]; then
		printf '[gd_resource type="EditorSettings" format=3]\n\n[resource]\nexport/android/java_sdk_path = "%s"\nexport/android/android_sdk_path = "%s"\n' \
			"$JAVA_HOME" "$ANDROID_HOME" > "$F"
	fi
fi
