# Building Solar Horizon

## What you need

| For | You need |
|---|---|
| Playing on a computer, changing the game | [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/), standard edition |
| Building the APK | Godot's Android export template, JDK 17 or later, Android SDK with build-tools 35, Python 3, and a Vulkan driver |
| Remaking the assets | Python 3.11 or later and `ffmpeg`, see [below](#remaking-the-assets) |

The scripts are for Linux and macOS, but I could only try them on Linux. On Windows run them in WSL, or press the
buttons in the editor.

The first import turns every texture into the compressed formats phones and computers use. That takes a few minutes, once.

## Check

```bash
GODOT=/path/to/godot tools/check.sh
```

This runs without a screen. It imports the project and stops at any script or import error. Then it runs these side by
side:

* **Test suite** (`tests/run_tests.gd`): more than 3100 checks. Data files fit together. Planets stand where they stood on
  known dates, such as the eclipse of 2017. The ground you see is the one you stand on.
  * *Flights:* from the pad of one world to the pad of the next, through all 18, in the time the map said, with a walk on
    each. The ship comes in from twelve directions, sinks onto its legs softly, and nothing on the way is a jolt. At random
    places it comes down level, over the hills in between and not through them.
  * *Safe places:* whoever lands, calls the ship, loads a save or is rescued never ends up in lava, in water, on a slope,
    inside a building or in the clouds below a station.
  * *Saves:* a file that was cut off is survived, by its copy if need be. What the first version of the game left behind
    comes aboard.
  * *Looks:* the ship can stand in the shade of a hill while the astronaut is in the sun. Whatever a world needs is in
    memory before the ship gets there, and rocks and trees stand there in time even at full speed. Nobody walks through a
    stone. The view stays clear of the ground, of decks and of the astronaut's back.
  * *Interface:* no button is too small and no text is cut off on a long phone, an old phone and a tablet. The marks at
    the edge of the screen can all be read, whichever way the player looks. There is room for all buttons that can be up
    at the same time. A radio message waits while a menu is open.
  * *The rest:* sounds that loop do so without a click, the speed report counts right, and whoever leaves right after the
    start is not kept waiting.
* **Fingers** (`src/dev/touchtest.gd`): sends the touch events a phone would send. Walk, jump, scan, open and close the
  menus, board, fly, land, save, continue, and go to the Moon, all with taps and drags on the buttons. At the end it
  looks at every world once.
* **Story bot** (`src/dev/autoplay.gd`): plays the whole story in three parts with the same controls a player has.
* **Restless bot** (the same file): a player who does things in the wrong order. At every step it may fly off to another
  world, quit and continue, faint, lose the ship, or spend what the story needs on something else. After that it only
  follows what the game shows. If the game does not lead it back to the story, the check fails.

Both bots and some groups of the tests also watch every step for what a still picture does not show: a camera that leaps,
sunlight that goes out or flares up at once, a burner that stutters, buttons and marks that blink (`src/dev/steady.gd`),
buttons that lie on each other, and words that vanish or change all at once (`src/dev/tidy.gd`). One of those is enough to
fail. So is anything left in memory when the game closes.

`tools/check.sh import` and `tools/check.sh play` do one half each. `tools/check.sh play 7` sends out another restless
player: every number is a different one. Logs are in `build/check/`.

One group of tests alone: `godot --headless --path . --script res://tests/run_tests.gd -- only=drive`

### Does the drawing keep to the rules of Vulkan?

A computer often forgives a mistake that makes a phone flicker or crash. After changing shaders, or the way something is
drawn, let Vulkan's validation layer look on (`sudo apt install vulkan-validationlayers`, add `--gpu-validation`):

```bash
VK_LAYER_ENABLES=VK_VALIDATION_FEATURE_ENABLE_SYNCHRONIZATION_VALIDATION_EXT \
  godot --gpu-validation --path . res://src/dev/director.tscn -- script=scene.json out=pictures
```

One complaint is normal: `VUID-VkSubpassDescription2-externalFormatResolve-09338`. It is the engine's own, an empty project
with edge smoothing gets it as well. Ten scenes, from the base to the gate and the menus, gave no other. `scene.json` is a
director script, see [below](#developer-scenes).

## Build the APK

Tell Godot once where the JDK and the Android SDK are (*Editor Settings → Export → Android*), and install the export
templates (*Editor → Manage Export Templates*). Or let the CI script do both:

```bash
export GODOT=$HOME/godot/godot JAVA_HOME=/path/to/jdk ANDROID_HOME=/path/to/android-sdk
tools/ci/get_godot.sh templates
```

Then:

```bash
tools/build_apk.sh            # build/SolarHorizon.apk, about 395 MB
adb install -r build/SolarHorizon.apk
```

The script does not trust the export. It fails if scripts have errors, if any shader was not compiled into the APK
(that needs a Vulkan driver, and without them the game stutters at every new sight), if a library is not ready for
phones with 16 KB memory pages, if test or developer files slipped in, or if the signature is not valid.

**It does not use Godot quite as it is.** `tools/patch_engine.py` makes a copy of the editor and of the Android template in
`build/engine/`, and adds a second way to read shadow maps to the text of their shaders. The game uses it on phones with
an Adreno 8xx, whose driver can make the ground flicker otherwise ([more about that](RESEARCH.md#1-drawing-it-on-a-phone)).
On all other phones nothing changes. An APK exported from the editor lacks this one thing and is fine apart from it. The
change fits Godot 4.7.2 only. With another version the script stops and says so, and `PLAIN_GODOT=1 tools/build_apk.sh`
builds without it.

If you export from the editor after changing a shader, delete `.godot/exported` first. Godot keeps compiled shaders there
and does not always notice that they are out of date. The script does this by itself.

A new shader also has to be listed in `src/core/warmup.tscn`: that is where the export looks for them, and what the game
shows the graphics driver behind the loading screen. A test complains if one is missing.

No graphics card? Mesa's software driver is enough: `sudo apt install mesa-vulkan-drivers xvfb`

## Signing

Android installs an update only if it is signed with the same key as the version on the phone. If not, the old one has to
be uninstalled first, and its progress goes with it. So there are two keys:

* **The test key**, `tools/test.keystore`. The script takes it by itself, here and on GitHub, so that every test build
  installs over the one before. It is public, and anybody can sign anything with it: never publish with it.
* **The real key**, for players. Make it once, and keep it safe and out of this repository. If it is lost, nobody can
  update the game any more.

  ```bash
  keytool -genkeypair -keystore release.keystore -alias solarhorizon -keyalg RSA -keysize 4096 -validity 10000
  KEYSTORE=$PWD/release.keystore KEYSTORE_USER=solarhorizon KEYSTORE_PASS=... tools/build_apk.sh publish
  ```

  With `publish` the script stops if one of the three is missing, or if the APK comes out signed with the test key.

A version with the real key does not install over a test build. Testers have to uninstall that one, once.

**What carries over.** From one test build to the next, everything. Version 0.1, the game before the rebuild, kept its
journey in `save_data.json`. That journey cannot go on, because the story and the places are new. But if the file is there,
its ore, its mining beam, oxygen tanks and engines, and its discoveries come aboard with a new journey, and the title says so
(`src/core/legacy.gd`). It is there on a computer, and on a phone if 0.1 was signed with the key you build with now.

Google Play wants an app bundle (AAB) instead of an APK, with big files split off into asset packs. That needs Godot's
Gradle build and is not set up here.

## Continuous integration

With Android SDK build tools available, the APK build compresses large textures that benefit from
ZIP compression, then realigns and signs the package. Texture data stays byte-for-byte identical.

`.github/workflows/ci.yml` runs on pushes to `main` and to branches that start with `claude/`, on pull requests to
`main`, and by hand (*Actions → CI → Run workflow*). It runs everything under *Check*, builds the APK with the test key and
keeps it as the artifact `SolarHorizon-test-apk`. Runs started by a push or by hand also attach
`SolarHorizon.apk` to a GitHub release tagged `v<version>-build.<run number>`. Builds from branches
other than `main` are prereleases. CI releases leave the Latest release badge for production builds.
Pull request runs keep the APK under Actions artifacts. The release job uses GitHub's workflow token.

`.github/workflows/publish.yml` builds the APK for players: only by hand (*Actions → Publish → Run workflow*), only from
`main`, and only after somebody has approved the run. Until then GitHub does not give it the key. To set that up, once:

1. *Settings → Environments → New environment*, with the name `production`.
2. There, under *Required reviewers*, yourself, and under *Deployment branches and tags*, only `main`.
3. Under *Environment secrets*, `KEYSTORE_BASE64` (`base64 -w0 release.keystore`), `KEYSTORE_USER` and `KEYSTORE_PASS`.

If they are among the secrets of the repository already, take them out there, because every workflow on every branch can
read those. For public repositories all of this is free ([GitHub's rules][environments]).

[environments]: https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments

## Developer scenes

They are in `src/dev/` and never end up in the APK.

| Scene | What it does | Example |
|---|---|---|
| `autoplay.tscn` | Bot that plays the story | `godot --headless --path . res://src/dev/autoplay.tscn -- from=wake to=to_io` |
| `touchtest.tscn` | Taps and drags like a player, checks what happens, counts shaders that were built late | `godot --path . res://src/dev/touchtest.tscn -- part=1` |
| `director.tscn` | Plays a small script and takes pictures | `godot --path . res://src/dev/director.tscn -- script=scene.json out=pictures` |
| `viewer.tscn` | Takes pictures of any place on any world at any hour | `godot --path . res://src/dev/viewer.tscn -- shots=list.json out=pictures` |

Add `film=<folder>` to the bot and take away `--headless`, and it keeps a picture of every new situation, a quick way to
look over the whole game after a change. A director script is a JSON list. This one flies over Tokyo at dusk:

```json
[{"do": "new"}, {"do": "story", "step": "free"},
 {"do": "place", "body": "earth", "lon": 139.9, "lat": 34.35, "hour": 110},
 {"do": "hover", "alt": 1500, "yaw": -14, "pitch": -9, "speed": 200},
 {"do": "run", "t": 1.2, "throttle": 0.6}, {"do": "shot", "name": "tokyo"}]
```

With `"film": "tokyo"` in the `run` step it keeps every frame of it, to look for things that flicker or pop up. Start Godot
with `--fixed-fps 30` for that. A `shot` waits until all rocks and plants are there. With `"asis": 1` it takes what a
player would see at that moment, and `"rest": 20` in the `run` step gives the other threads 20 ms per frame to get there.
With `sound` after the name of the script and `--write-movie sound.avi` before the scene, Godot records what is to be
heard, in step with the pictures.

## Changing the game

Most of it is data. Steps of the story, lines and hints are in `data/story.json`, upgrades and prices in
`data/upgrades.json`, landing sites in `data/sites.json`, the look of each world in `data/worlds.json`,
`data/terrain.json` and `data/atmospheres.json`. The tests check that they still fit together.

## Remaking the assets

The finished assets are in the repository, so this is only for changing them.

```bash
python3 -m venv venv && . venv/bin/activate
pip install numpy scipy numba opencv-python-headless pillow tifffile imagecodecs bpy
```

`bpy` is Blender as a Python module. It exists only for certain Python versions, see [its page](https://pypi.org/project/bpy/).

| What | Command |
|---|---|
| Planet maps, 3 GB of downloads | `tools/pipeline/get_maps.sh maps` |
| Colour, relief and height of a world | `python tools/pipeline/maps.py maps assets/planets previews earth moon mars …` |
| Terrain smaller than the maps show | `python tools/pipeline/tiles.py assets/tiles previews` |
| What lies on the ground around the pads: paths, wheel tracks, basalt, cracks | `python tools/pipeline/sitemaps.py assets/sites previews` |
| Pack the heights, after both of these | `python tools/pipeline/pack_heights.py` |
| Air | `python tools/pipeline/atmosphere.py assets/atmo previews` |
| Milky Way and stars | `python tools/pipeline/sky.py maps assets/sky` |
| Clouds | `python tools/pipeline/cumulus.py`, `python tools/pipeline/noise.py assets/noise` |
| Io's plume | `python tools/pipeline/plume.py assets/fx/plume.png` |
| Ground scans | `python tools/pipeline/materials.py downloads assets/ground`, `python tools/pipeline/frost.py assets/ground` |
| Rocks | `python tools/models/rocks.py downloads assets/scatter work` |
| Larger shapes: fins, basalt steps, slabs of ice | `python tools/models/outcrops.py assets/scatter work` |
| Plants | `python tools/models/plants.py assets/scatter work` |
| Ship, astronaut | `python tools/models/ship.py assets/models work bake`, the same with `astronaut.py` |
| Meridian hull, hatch and relay | `blender -b --python-exit-code 1 --python tools/models/meridian.py -- assets/models` |
| AURORA, Flight Control and Kestrel | `blender -b --python-exit-code 1 --python tools/models/aurora.py -- assets/models` |
| Cockpit and ship upgrades | `python tools/models/cockpit.py assets/models` and `python tools/models/fittings.py assets/models` |
| Base, relics, relays, crystals | `python tools/models/props.py assets/models work all` |
| Sounds and music | `python tools/audio/sfx.py`, `python tools/audio/music.py` |
| App icon, shapes of the interface | `python tools/make_icon.py`, `python tools/make_shapes.py` |
| Godot's import settings, after adding files | `python tools/setup_imports.py` |

Where the originals come from, and under which terms: [assets/LICENSES.md](../assets/LICENSES.md).
