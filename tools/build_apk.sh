#!/usr/bin/env bash
# Builds build/SolarHorizon.apk.
#   GODOT=/path/to/godot tools/build_apk.sh [debug]
# Needs the Godot 4.7.2 export templates, a JDK (17+) and the Android SDK (build-tools 35) set in the editor settings.
# Signs with $KEYSTORE / $KEYSTORE_USER / $KEYSTORE_PASS, or makes a local debug key.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
mkdir -p build
KEYSTORE=${KEYSTORE:-$PWD/build/debug.keystore}
KEYSTORE_USER=${KEYSTORE_USER:-androiddebugkey}
KEYSTORE_PASS=${KEYSTORE_PASS:-android}
if [ ! -f "$KEYSTORE" ]; then
	keytool -genkeypair -v -keystore "$KEYSTORE" -alias "$KEYSTORE_USER" -storepass "$KEYSTORE_PASS" -keypass "$KEYSTORE_PASS" \
		-keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
fi
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=$KEYSTORE GODOT_ANDROID_KEYSTORE_RELEASE_USER=$KEYSTORE_USER GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=$KEYSTORE_PASS
export GODOT_ANDROID_KEYSTORE_DEBUG_PATH=$KEYSTORE GODOT_ANDROID_KEYSTORE_DEBUG_USER=$KEYSTORE_USER GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=$KEYSTORE_PASS
python3 tools/setup_imports.py
MODE=--export-release; [ "${1:-}" = debug ] && MODE=--export-debug
# Shaders are compiled into the APK ahead of time, and that needs a Vulkan device: any GPU, or Mesa's lavapipe in a virtual display.
if [ -z "${DISPLAY:-}" ] && command -v xvfb-run >/dev/null; then
	RUN="xvfb-run -a -s '-screen 0 640x360x24'"
else
	RUN=
fi
eval $RUN '"$GODOT"' --headless --path . --import >/dev/null 2>&1 || true
eval $RUN '"$GODOT"' --rendering-driver vulkan --rendering-method mobile --audio-driver Dummy --path . $MODE Android build/SolarHorizon.apk
ls -la build/SolarHorizon.apk
