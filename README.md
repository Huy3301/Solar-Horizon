# Solar Horizon

Fly from Adelaide to the edge of the real solar system, and find out who is calling.

Solar Horizon is a space exploration game for Android phones. You walk out of a base in South Australia, climb into
your ship, fly up through the sky into orbit, and land on any world between Mercury and Charon. There are no loading
screens between the ground, space and the next world. The planets are built from maps that NASA, USGS and NOAA publish,
at one fiftieth of their real size, and stand where they will really be on 16 August 2048.

![Morning at Adelaide Base](docs/base.jpg)

| | |
|---|---|
| ![Over the South Australian gulfs](docs/flight.jpg) | ![Leaving Earth](docs/orbit.jpg) |
| ![The Eagle at Tranquility Base](docs/moon.jpg) | ![Coming down in Jezero Crater](docs/landing.jpg) |
| ![Perseverance in Jezero Crater](docs/mars.jpg) | ![A lava pool and a volcano on Io](docs/io.jpg) |
| ![Jupiter over the ice of Europa](docs/europa.jpg) | ![Galle Station over the clouds of Neptune](docs/station.jpg) |
| ![Saturn](docs/saturn.jpg) | ![Huygens on the shore of Titan](docs/titan.jpg) |
| ![The ice jets of Enceladus](docs/enceladus.jpg) | ![Tokyo at night](docs/night.jpg) |
| ![AURORA above South Australia](docs/aurora-cockpit.jpg) | ![Inside Flight Control](docs/aurora-gallery.jpg) |
| ![Meridian above Mars](docs/meridian.jpg) | ![The Orbital log](docs/orbital-log.jpg) |
| ![The solar map](docs/map.jpg) | ![The workshop](docs/workshop.jpg) |

All pictures are from the running game, with the screen a player sees.

## Play it

You need an Android phone with a 64-bit ARM processor, Vulkan, and about 1 GB of free space (the APK is about 400 MB). Without
Vulkan the game says so and closes.

1. Get `SolarHorizon.apk`. Every run of the [CI workflow](.github/workflows/ci.yml) keeps one under *Artifacts*, or
   [build it yourself](docs/BUILD.md).
2. Open the APK on your phone. If you already play, choose **Update** to keep your journey.
   The GitHub test builds from 1.1 onward share a [signing key](docs/BUILD.md#signing).
3. If Android refuses the update, **keep the existing app installed**. Uninstalling erases the local save.
   Check the version and signing key. An older test build or a separately signed release needs an update
   from the same signer.

If the phone refuses:

* **Samsung:** newer Galaxy phones block every app that does not come from a store. Switch off *Settings → Security and
  privacy → [Auto Blocker][blocker]*, install the game, and switch it on again.
* **Google** wants developers to be registered: in Brazil, Indonesia, Singapore and Thailand since 30 September 2026, in
  other countries [from 2027][verify]. This one is not. Installing with `adb install` from a computer works all the same,
  and so does Android's own [advanced flow][flow], after a day of waiting.

[blocker]: https://www.samsung.com/au/support/mobile-devices/protect-your-galaxy-device-with-the-new-auto-blocker-feature/
[verify]: https://developer.android.com/developer-verification/guides
[flow]: https://android-developers.googleblog.com/2026/03/android-developer-verification.html

The game needs no internet connection, collects nothing, and asks for one permission: to vibrate.

## How it goes

Something in the outer solar system is sending a five-note signal. It echoes from five places much closer to home.

At every world the round is the same: **fly there, land, look around on foot, scan what you find, mine what you need,
build a better ship, and move on.** The story has 43 steps in seven chapters and takes you from Earth to Pluto. An
orange marker always shows where to go next, and if you wander off to other worlds, Drive leads you back to it.

* **Eighteen worlds to land on and walk around.** The story leads to seven of them: Adelaide Base, Tranquility Base,
  Jezero Crater, Loki Patera, Conamara Chaos, the Shangri-La shore and Sputnik Planitia. Mercury, Venus, Ganymede,
  Callisto, Enceladus, Triton and Charon wait for whoever wanders off. Jupiter, Saturn, Uranus and Neptune have no ground,
  so a station floats over their clouds. Everywhere else you can land wherever the ground is good.
* **Seven waystones** on the worlds the story leaves out, each in a place worth seeing.
* **Seven kinds of upgrade** in 20 steps, built from what you mine: drive, engines, shield, jetpack, oxygen, mining beam
  and scanner. The drive decides how far out you can go.
* The starter suit has a compact pack and a plain helmet. Each jetpack, oxygen, mining beam or scanner
  upgrade adds visible gear. **Suit change** in the Workshop shows what the next tier adds.
  Existing saves equip their upgrades automatically and keep the chosen paint.
* On foot, open **Workshop**, choose an upgrade and tap **Find** for a missing material available nearby.
  The orange marker guides you to the deposit. It moves to the next one when the first runs out.
  Your mission marker returns when you have enough, board the ship or tap **Stop tracking**.
* **A codex** with 77 entries, including the field logs from six optional expeditions.
* **Survey runs:** timed flights through rings on all 18 worlds. Fly through the blue ring to start.
  Guidance follows the orange rings, then returns to your plotted course. Each split shows how far ahead
  or behind you are for the next medal. After gold, chase your personal best.
* Seven starting colours for ship and suit. Read all seven waystones for Turquoise. Expeditions unlock Rose and Aurora.

You cannot lose what you have collected. Running out of oxygen or hitting a mountain takes you back to the ship or the
pad, and that is all. The game saves by itself, and when a call or another app comes in between, it waits in its menu.

## Living Worlds · 1.5.0

Fly low over Jezero Crater and watch the south-east rim. A band of dust rolls over the ridge about
every three minutes. The flight display gives its distance upwind. Stop to see when it will reach
you. Land by the pad for shelter, or walk out towards the rover and watch the wind fill your tracks.

[See Jezero before and during the storm](docs/LIVING_WORLDS.md)

## Salvage · 1.4.0

**The Silent Freighter** starts after **Last light**. Return to the centre desk in Flight Control and
tap **Briefing**. Vale has a lead on a missing cargo ship. You can accept it with the starter ship.
You'll need the first Drive upgrade to reach Mars.

**Journey → Expeditions → Orbital log** shows your next step, the relay's location and your recovered
records. Plot the route there or choose **Map → Mars → Meridian wreck**. For the surface, choose
Jezero's usual route on the Mars card. Orbital trips leave your field expedition selected.

On Meridian, find the registry panel, read the log and compare the two pressure gauges. Hold **Cut**
at the safe hatch. The cut stays where you left it. Recover the relay and bring it back to AURORA.
The relay travels as protected cargo. It cannot be spent in the Workshop.

[Salvage field notes and checks](docs/SALVAGE.md)

## Orbital · 1.3.0

**AURORA Station** is open to the starter ship. Pick **Map → Earth → AURORA Station**, take off and tap
**Drive**. The ship stops with the berth in view. Tap **Dock** to come in, or fly the approach by hand.
Look for the lit side of the deck. Dock becomes available within 650 m on the approach side, at least
9 m above the pad and at 70 m/s or slower. **Stop** breaks off the approach before final capture.

**Last light** starts in Flight Control. Exit the ship and follow the deck lights through the central door.
Your boots grip the deck automatically. Listen at the desk, then compare the pilot's signal with the
consoles by the windows. Watch the rescue through the glass. You can leave and continue from your save.

Walk back to Horizon, board and tap **Undock**. For Adelaide, choose **Map → Earth → Set course to the pad**.
The [roadmap](docs/ROADMAP.md) and [field notes](docs/ORBITAL.md) track the rest of the expansion.

## Frontiers · 1.2.0

**Try Night shift at Adelaide Base.** Open **Journey → Expeditions** to compare routes, see Drive
requirements and read any signals you’ve decoded. On foot, tap **Track signal** and follow the orange
diamond until the prompt says **Tap Scan**. The first reading leads to a second site. Scan both to earn
four units of material and read the two logs.

| World | Expedition | Reward |
|---|---|---|
| Earth | Night shift | Carbon |
| Moon | Quiet ground | Helium-3 |
| Mars | Last descent | Iron |
| Europa | Under the ice | Water ice |
| Titan | Rain gauge | Tholin |
| Pluto | Cold storage | Nitrogen ice |

The radar symbol on the map marks unfinished expeditions. Each pair pays once, in either order.
Choose **Set course** in Expeditions to plot a route to another world. Your selected expedition survives
boarding and reloading. Step out near the landing site to pick up the walk again, or use **Stop tracking**
to clear it. Your readings stay in the Codex.
The first completed pair unlocks **Rose** in **Workshop → Paint**. Collect all six pairs for **Aurora**.
Each world's exploration percentage counts its world and landing site entries, local discoveries,
survey run and any relay or waystone.

Turn on **Settings → Cockpit in flight** to look out the side windows from the pilot's seat in manual flight
and Drive. The flight camera holds the angle you leave it at. Tap the crosshair next to the map, press
`H`, or click the right stick to ease back to the forward view. A new look input interrupts the return.
The camera moves outside for landing. The Workshop shows how each engine, Drive or shield upgrade
changes the ship. Existing saves equip the parts automatically.

On Mars and Titan the wind rises and falls with the drifting dust or haze. On the Moon, boot sprays fall
back under gravity. **Low** graphics skips these extra particles.

## Controls

The left thumb moves, the right thumb looks, and the buttons change with what you can do at that moment.

| | Touch | Keyboard | Gamepad |
|---|---|---|---|
| Walk, steer | Left side of the screen, anywhere | `W A S D` or arrows | Left stick |
| Look | Right side of the screen, drag | `I J K L` | Right stick |
| Look ahead in flight | Crosshair next to the map | `H` | Right stick click |
| Run, boost | Stick past its edge, **Boost** | `Shift` | `LB` or press the left stick |
| Jump, then hold for the jetpack | **Jump** | `Space` | `A` |
| Board, listen, link, read log, recover, install | The button with that word | `E` | `X` |
| Scan | **Scan** | `C` | `Y` |
| Mine or cut | Hold **Mine** or **Cut** | `F` | `RT` |
| Accelerate, release to hover | Hold **Forward** | Hold `R` | Hold `RT` |
| Take off, land, dock, undock, stop landing | **Take off**, **Land**, **Dock**, **Undock**, **Stop** | `G` | `B` |
| Move the landing spot | Stick, while landing | `W A S D` or arrows | Left stick |
| Fly to the chosen world, stop | **Drive to …**, **Stop here** | `T` | D-pad up |
| Map, menu | Top right | `M`, `Esc` | Back, Start |

The Back swipe sleeps while you play, so a thumb at the edge of the screen cannot open the menu by accident. Swipe down
from the top first and it works.

Menus are for fingers, also with a gamepad connected. On a computer the mouse is a finger.

Flight tips

* **Land does the landing.** Tap it and take your hands off. The ship finds the pad by itself, or level ground if there
  is no pad around. A ring shows where it will stand. If you like another spot better, push the stick and the ring moves;
  over rocks, water, lava or a slope the ship waits.
* **Plot a course** on the map. The cue below the compass shows how to steer and how long Drive would take.
  Tap Drive to fly the route automatically. The ETA counts down to the approach. Stop here returns control and
  keeps the course plotted. Near the pad, the cue shows local distance and an ETA when closing on the target.
* **Hold Forward** while steering the nose where you want to go. Hold **Boost** for extra thrust. Release both
  to slow to a hover. On keyboard or gamepad, `V` or `LT` can brake while thrust is held.
* **Fly into space manually** by pointing above the horizon and holding Forward. Warp starts automatically as
  you build speed beyond the atmosphere. Let go to drop out of warp. Plot a course for automatic Drive.

## Graphics settings

The game picks a level for your phone on the first start and then watches frame time and temperature. If either gets
too high it lowers the resolution first and the level second. You can choose for yourself under Settings → Graphics.
Should a level crash your phone's graphics driver, the game notices at the next start and goes one down.

| | Low | Medium | High | Ultra |
|---|---|---|---|---|
| Resolution of the 3D picture | 60 % | 72 % | 85 % | 100 % |
| Edge smoothing | 2× | 4× | 4× | 4× |
| Shadow map | 1024 | 2048 | 4096 | 4096 |
| Rocks and plants | 35 % | 65 % | 100 % | 135 % |

Frame rate: 30, 60 or 120. The buttons come in four sizes.

**How well does it run on yours?** The game counts every frame while you play. *Settings → Speed → Copy report* puts a table
into the clipboard: how long 50, 95 and 99 % of the frames took in each place, the worst one, the resolution, the heat,
and whether any shader was built late. A flight from Adelaide to the Moon and Mars, about 15 minutes, says the most. If
you open an issue, please paste it there. The game itself sends nothing.

## How it is made

* **Engine:** Godot 4.7.2 with its Mobile renderer on Vulkan. All game code is GDScript, with no plugins.
* **Ground:** nested rings of detail around the camera, computed on the graphics chip from real elevation maps, plus
  eroded terrain for everything smaller than a satellite can see. It is the same ground from a pebble at your feet to
  the view from orbit.
* **Air:** real scattering, after Sébastien Hillaire's method, from small tables baked for each world. Blue noon and red
  dusk on Earth, a butterscotch sky on Mars and orange fog on Titan all come from the same code.
* **Flight:** no canned animations. Taking off, landing and crossing the solar system are all flown by the ship itself,
  within limits for speed and acceleration, so nothing jumps and you can step in at any moment.
* **Made by script:** ship, astronaut, base, relics, plants, clouds, sounds and music come out of the Python in
  [`tools/`](tools). Rocks and ground are photo scans from Poly Haven.

[docs/RESEARCH.md](docs/RESEARCH.md) explains which techniques went in, which did not, and why, with sources.

```
data/       story, codex, upgrades, sites, worlds: plain JSON
shaders/    ground, sky, water, clouds, gate, effects
src/
  astro/    double precision, planet positions
  world/    ground, air, clouds, rocks, collisions
  ship/     flight, landing, drive
  foot/     astronaut, jetpack
  play/     game.gd joins everything; camera, scanner, story, survey runs
  sites/    base, relays, deposits, gate
  ui/       touch controls, HUD, map, workshop, codex, settings
  fx/ audio/ core/
  dev/      story bot, touch test, camera director (not in the APK)
tests/      test suite
tools/      checks, APK build, and everything that made the assets
```

## Work on it

```bash
GODOT=/path/to/godot tools/check.sh       # import, test suite, and the whole story played by two bots
godot --path . --script res://tests/ground.gd  # ground shader checks with a display and the Mobile renderer
GODOT=/path/to/godot tools/build_apk.sh   # makes and checks build/SolarHorizon.apk
```

Or open `project.godot` in Godot 4.7.2 and press F5. Signing, CI and the asset scripts are explained in
[docs/BUILD.md](docs/BUILD.md).

## What has been tested, and what has not

* The test suite passes, more than 3,100 checks. Among them are 18 flights from pad to pad, each with a landing, a walk and
  a look at how long it took. A bot plays the story from the first step to the last. So does a restless one that flies off
  to other worlds, quits and continues, faints, and spends its materials on the wrong things.
* A touch test plays the game with fake fingers inside an Android 13 emulator: title, walking, jumping, scanning, menus,
  boarding, take-off, flight, saving, the trip to the Moon, landing, stepping out, and a look at all 18 worlds.
  Everything the graphics driver has to prepare is ready before play starts.
* **It has not run on a real phone yet.** The emulator draws in software, so it says nothing about speed. What I can say is
  the load: about 170 draw calls and 170,000 triangles in a typical picture, 430 and 400,000 at worst. If it stutters or
  gets hot on yours, that is worth an issue with the speed report in it (*Settings → Speed → Copy report*).
* The newest Snapdragon phones (Galaxy S25 and S26, for example) have a driver fault that made the ground flicker in
  another game with this engine. This game is built to avoid it, but that, too, still has to be seen on a real phone.

## Credits

Maps: NASA, USGS Astrogeology, NOAA, and [Solar System Scope](https://www.solarsystemscope.com/textures/) (CC BY 4.0).
Scans: [Poly Haven](https://polyhaven.com) (CC0). Font: Figtree (OFL). Icons: Tabler (MIT).
The full list is in [assets/LICENSES.md](assets/LICENSES.md), and in the game under Credits.
