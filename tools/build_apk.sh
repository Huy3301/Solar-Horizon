#!/usr/bin/env bash
# Builds build/SolarHorizon.apk and checks it.
#   GODOT=/path/to/godot tools/build_apk.sh [debug]
# Needs the Godot 4.7.2 export templates, a JDK (17+) and the Android SDK (build-tools 35) set in the editor settings.
# Signs with $KEYSTORE / $KEYSTORE_USER / $KEYSTORE_PASS, or makes a local debug key.
# With PLAIN_GODOT=1 it takes Godot as it is, without tools/patch_engine.py.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
APK=build/SolarHorizon.apk
mkdir -p build
touch build/.gdignore
KEYSTORE=${KEYSTORE:-$PWD/build/debug.keystore}
KEYSTORE_USER=${KEYSTORE_USER:-androiddebugkey}
KEYSTORE_PASS=${KEYSTORE_PASS:-android}
if [ ! -f "$KEYSTORE" ]; then
	keytool -genkeypair -keystore "$KEYSTORE" -alias "$KEYSTORE_USER" -storepass "$KEYSTORE_PASS" -keypass "$KEYSTORE_PASS" \
		-keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
fi
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=$KEYSTORE GODOT_ANDROID_KEYSTORE_RELEASE_USER=$KEYSTORE_USER GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=$KEYSTORE_PASS
export GODOT_ANDROID_KEYSTORE_DEBUG_PATH=$KEYSTORE GODOT_ANDROID_KEYSTORE_DEBUG_USER=$KEYSTORE_USER GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=$KEYSTORE_PASS
MODE=release; [ "${1:-}" = debug ] && MODE=debug

tools/check.sh import

# A copy of Godot and of its Android template with a second way to read shadow maps, for the driver of Adreno 8xx.
# Both have to change: one compiles the shaders, the other uses them.
if [ -z "${PLAIN_GODOT:-}" ]; then
	echo "== engine"
	OWN=$PWD/build/engine
	T=godot/export_templates/4.7.2.stable/android_$MODE.apk
	EDITOR=$(command -v "$GODOT")
	TEMPLATE=${XDG_DATA_HOME:-$HOME/.local/share}/$T
	[ -f "$TEMPLATE" ] || TEMPLATE="$HOME/Library/Application Support/Godot/${T#godot/}"
	[ -f "$TEMPLATE" ] || { echo "Godot's Android export template is missing. Install it in the editor, or with tools/ci/get_godot.sh templates"; exit 1; }
	if [ ! "$OWN/editor" -nt "$EDITOR" ] || [ ! "$OWN/editor" -nt tools/patch_engine.py ]; then
		python3 tools/patch_engine.py "$EDITOR" "$OWN/editor"
		if command -v codesign >/dev/null; then codesign --force --sign - "$OWN/editor"; fi          # macOS starts nothing unsigned
	fi
	if [ ! "$OWN/$T" -nt "$TEMPLATE" ] || [ ! "$OWN/$T" -nt tools/patch_engine.py ]; then
		python3 tools/patch_engine.py "$TEMPLATE" "$OWN/$T"
	fi
	GODOT=$OWN/editor
	export XDG_DATA_HOME=$OWN          # where it looks for the template
fi

# Shaders are compiled into the APK ahead of time, and that needs a Vulkan device: any GPU, or Mesa's lavapipe in a virtual display.
RUN=()
if [ -z "${DISPLAY:-}" ] && command -v xvfb-run >/dev/null; then
	RUN=(xvfb-run -a -s "-screen 0 640x360x24")
fi
rm -f "$APK"
# Godot keeps compiled shaders from earlier exports, and puts them in again even if they were made from older code.
rm -rf .godot/exported
echo "== export"
"${RUN[@]}" "$GODOT" --rendering-driver vulkan --rendering-method mobile --audio-driver Dummy --path . --export-$MODE Android "$APK" > build/export.log 2>&1 || true
if [ ! -s "$APK" ] || grep -nE "SCRIPT ERROR|Parse Error|Project export for preset .* failed|Cannot export project" build/export.log; then
	tail -30 build/export.log
	echo "EXPORT FAILED"; exit 1
fi

# What a phone would refuse, or what would make it stutter.
echo "== check"
python3 - "$APK" <<'PY'
import collections, glob, re, struct, sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
names = z.namelist()
raw = open(sys.argv[1], 'rb')
bad = []
libs = [n for n in names if n.endswith('.so')]
for n in libs:
    # phones with 16 KB memory pages need every loadable part of the library, and the library itself if stored as is, on 16 KB steps
    e = z.read(n)
    off, size, count = struct.unpack_from('<Q', e, 32)[0], *struct.unpack_from('<HH', e, 54)
    parts = [struct.unpack_from('<II6Q', e, off + k * size) for k in range(count)]
    if any(p[0] == 1 and p[7] % 16384 for p in parts):
        bad.append(n + ' is not built for 16 KB pages')
    i = z.getinfo(n)
    raw.seek(i.header_offset + 26)
    a, b = struct.unpack('<HH', raw.read(4))
    if i.compress_type == 0 and (i.header_offset + 30 + a + b) % 16384:
        bad.append(n + ' is not aligned to 16 KB')
if not libs:
    bad.append('no native library')
baked = [n for n in names if '/shader_cache/' in n]
kinds = collections.Counter(re.search(r'shader_type\s+(\w+)', open(f).read())[1] for f in glob.glob('shaders/*.gdshader'))
for kind, folder in (('spatial', 'SceneForwardMobileShaderRD'), ('canvas_item', 'CanvasShaderRD')):
    # one subfolder for each way to compile them, and each has to hold every shader of the game
    least = min(collections.Counter(n.rsplit('/', 1)[0] for n in baked if '/%s/' % folder in n).values(), default=0)
    if least < kinds[kind]:
        bad.append('only %d of %d %s shaders are baked in (is there a Vulkan device? are all of them in src/core/warmup.tscn?)' % (least, kinds[kind], kind))
for want in ('assets/data/story.json', 'assets/assets/atmo/earth.atm', 'assets/assets/planets/earth/height.json', 'assets/assets/ui/fonts/OFL-Figtree.txt', 'assets/assets/ui/icons/LICENSE.txt'):
    if want not in names:
        bad.append('missing ' + want)
for n in names:
    if n.startswith(('assets/src/dev/', 'assets/tests/', 'assets/tools/')):
        bad.append('should not be in there: ' + n)
print('%d files, %s, %d baked shader files' % (len(names), ', '.join(libs), len(baked)))
sys.exit('\n'.join(bad) if bad else 0)
PY
[ -n "${PLAIN_GODOT:-}" ] || python3 tools/patch_engine.py --check "$APK"
SIGNER=$(command -v apksigner || ls -d "${ANDROID_HOME:-/nonexistent}"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -1 || true)
[ -n "$SIGNER" ] && "$SIGNER" verify --verbose "$APK" 2>/dev/null | grep -E "^Verifie[sd]"
ls -la "$APK"
