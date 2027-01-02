# Living Worlds · The wind at Jezero

![A dust front rolls over the south-east ridge on Mars](jezero-crest.jpg)

## A field flight

Choose **Map → Mars → Set course** to fly to Jezero Crater. Approach the pad, stop a couple of hundred metres above
the ground and look south-east. The air is usually clear enough to see the opposite wall of the crater.
Watch for a bright rolling edge above it. A front passes a fixed point every 200 seconds of play.

The forecast appears about 30 seconds before the leading edge reaches you. In flight, it gives
the distance upwind to the front. Hold position for a countdown. Flying into the front shortens
the wait. On the way out, climb above 380 metres of ground clearance to clear the local haze.

| By the rover in clear air | The same view inside the front |
| --- | --- |
| ![Rover and distant ridges](jezero-clear.jpg) | ![Rover as the distant ridges disappear](jezero-storm.jpg) |

Land near the Jezero pad. Look for **Sheltered** below your objective and listen to the wind drop.
Walk back out towards the rover. Look behind you after a dozen steps. In the strongest wind a fresh
print disappears in about 14 seconds. Behind a ridge, the same print can outlast the whole storm.

![In the lee of the crater wall near the Jezero landing pad](jezero-shelter.jpg)

Weather costs no oxygen or health, never blocks takeoff or Drive and leaves the current expedition
selected. Any pilot who can reach Mars can try the flight. The freighter investigation is optional.

## How the front works

* The game projects a location in Mars coordinates onto a fixed wind axis. The saved solar clock
  carries a front 28 game metres each second along that axis. This keeps the front in place across
  changes of render origin. Restoring the clock restores the weather without adding save fields.
* Three terrain samples 16, 48 and 112 metres upwind estimate shelter. The slope to the skyline
  matters more than the height of the ridge alone. This first pass models terrain shelter only.
  The hull and individual props do not block wind.
* One moving density profile controls direct light, haze, the wind and rumble loops, and the
  close dust particles. Each boot print records its own exposure when placed. The game samples
  the front at each print four times a second, using the existing 220-slot MultiMesh.
* Medium and High draw one 80-triangle sheet with the existing cloud noise texture. The shader
  softens the crest and dissolves nearby fragments into local haze. Low skips the sheet and
  drifting particles. Forecasts, shelter, visibility, sound and trail erosion still work.

## Next field checks

Test on a phone at dusk, turn the cockpit view across the front and fly in both directions. Check
frame pacing when the bank fills the screen. Compare the forecast with actual arrival while hovering,
then repeat at Low quality. Fleet follows this release. A later weather pass can add local vortices and
a reason to compare sheltered and exposed survey sites.

## Android update

The 1.5.0 arm64 test APK uses package `com.solarhorizon.game`, version code 12 and the same test
certificate as 1.4.0. It passed v2 and v3 signing verification, 16 KiB alignment and archive
integrity checks. The package contains 114 baked shader files. After lossless texture packing,
it is 388,159,374 bytes, an increase of 144,034 bytes over Salvage. The template still warns about
an unused themed icon. The launcher points to the regular icon.

A 1.4.0 Mars save with a partly cut Meridian hatch retained its 1.25 seconds of cutting progress,
cargo, paint and field expedition. Saving again in 1.5.0 and reloading reproduced the position of
the front and the shelter at the pad. The screenshots above use Godot's mobile Vulkan renderer
with software rendering. Installation and frame timing on physical Android hardware remain untested.

## Regression results

Godot 4.7.2 passed 3,936 gameplay and resource checks, including 15 weather checks, plus 84 simulated
touch checks and all eight campaign bot segments. The flight checks covered all 18 pad-to-pad routes.
The weather group checks arrival, ridge cover, the location of the visible bank, erosion, reloading
the clock, origin changes and the transition to airless terrain.

Run `bash tools/check.sh` for the full suite. After import, run just the weather checks with
`godot --headless --path . --script res://tests/run_tests.gd -- only=weather`.
