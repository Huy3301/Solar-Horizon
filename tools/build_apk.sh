#!/usr/bin/env bash
# Builds build/SolarHorizon.apk and checks it.
#   GODOT=/path/to/godot tools/build_apk.sh [debug]
# Needs the Godot 4.7.2 export templates, a JDK (17+) and the Android SDK (build-tools 35) set in the editor settings.
# Signs with $KEYSTORE / $KEYSTORE_USER / $KEYSTORE_PASS, or makes a local debug key.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
APK=build/SolarHorizon.apk
mkdir -p build
KEYSTORE=${KEYSTORE:-$PWD/build/debug.keystore}
KEYSTORE_USER=${KEYSTORE_USER:-androiddebugkey}
KEYSTORE_PASS=${KEYSTORE_PASS:-android}
if [ ! -f "$KEYSTORE" ]; then
	keytool -genkeypair -keystore "$KEYSTORE" -alias "$KEYSTORE_USER" -storepass "$KEYSTORE_PASS" -keypass "$KEYSTORE_PASS" \
		-keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
fi
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=$KEYSTORE GODOT_ANDROID_KEYSTORE_RELEASE_USER=$KEYSTORE_USER GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=$KEYSTORE_PASS
export GODOT_ANDROID_KEYSTORE_DEBUG_PATH=$KEYSTORE GODOT_ANDROID_KEYSTORE_DEBUG_USER=$KEYSTORE_USER GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=$KEYSTORE_PASS
MODE=--export-release; [ "${1:-}" = debug ] && MODE=--export-debug

tools/check.sh import

# Shaders are compiled into the APK ahead of time, and that needs a Vulkan device: any GPU, or Mesa's lavapipe in a virtual display.
RUN=()
if [ -z "${DISPLAY:-}" ] && command -v xvfb-run >/dev/null; then
	RUN=(xvfb-run -a -s "-screen 0 640x360x24")
fi
rm -f "$APK"
echo "== export"
"${RUN[@]}" "$GODOT" --rendering-driver vulkan --rendering-method mobile --audio-driver Dummy --path . $MODE Android "$APK" > build/export.log 2>&1 || true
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
    # one subfolder for each way to compile them; the best filled one has to hold every shader of the game
    most = max(collections.Counter(n.rsplit('/', 1)[0] for n in baked if '/%s/' % folder in n).values(), default=0)
    if most < kinds[kind]:
        bad.append('only %d of %d %s shaders are baked in (is there a Vulkan device? are all of them in src/core/warmup.tscn?)' % (most, kinds[kind], kind))
for want in ('assets/data/story.json', 'assets/assets/atmo/earth.atm', 'assets/assets/planets/earth/height.json', 'assets/assets/ui/fonts/OFL-Barlow.txt', 'assets/assets/ui/icons/LICENSE.txt'):
    if want not in names:
        bad.append('missing ' + want)
for n in names:
    if n.startswith(('assets/src/dev/', 'assets/tests/', 'assets/tools/')):
        bad.append('should not be in there: ' + n)
print('%d files, %s, %d baked shader files' % (len(names), ', '.join(libs), len(baked)))
sys.exit('\n'.join(bad) if bad else 0)
PY
SIGNER=$(command -v apksigner || ls -d "${ANDROID_HOME:-/nonexistent}"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -1 || true)
[ -n "$SIGNER" ] && "$SIGNER" verify --verbose "$APK" 2>/dev/null | grep -E "^Verifie[sd]"
ls -la "$APK"
