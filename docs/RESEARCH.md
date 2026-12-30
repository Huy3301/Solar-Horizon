# Research, and what the game does with it

The brief was "the idea is there but the execution is not good". So before writing the new game I looked at how
other people solve the hard parts: planets you can land on, a believable sky on a phone GPU, flying with two thumbs,
and a first minute that makes somebody want a second one. This page lists what I found, what I did with it, and
where to find it in the code.

Where a source was only a blog or a forum post, it says so. Where I found nothing useful, it says that too.

## 1. Drawing it on a phone

| What the source says | What the game does | Where |
|---|---|---|
| Phone GPUs draw in small tiles that live in fast on-chip memory. Writing them out and reading them back is what costs. Reading the screen or depth texture forces exactly that. ([Godot, rendering architecture][arch]; [Vulkan guide][tbr]; [Qualcomm][qcom]) | One shadow pass, one main pass, glow and tone mapping. No shader reads the screen or the depth buffer. Heat, warp and white-out are drawn as geometry. | `shaders/` |
| Clearing at the start of a pass is free, extra passes and barriers are not. ([Arm, load and store][armls]; [Arm at Vulkanised 2025][arm25]) | No per-frame compute and no effects that need the finished picture. The only thing drawn on the side is the shade of the hills, 320 × 64 pixels on High. UI goes straight over the scene. | `src/ui/`, `src/world/sun_map.gd` |
| Vertices are cheap up to a point; very small triangles are not, because hidden-surface removal gets weaker. ([Arm 2025][arm25]; [Godot, GPU optimisation][gpuopt]) | The ground mesh keeps triangles about the same size on screen at every distance. Expensive light, haze and how high the shade of a mountain reaches are worked out per vertex, not per pixel. In 487 test pictures from all worlds, at the High level, half needed no more than 170 draw calls and 170 thousand triangles, nine in ten no more than 330 and 305 thousand, and the worst 431 and 396 thousand. | `src/world/clipmap.gd` |
| Transparent layers are the classic way to run out of fill rate. ([Godot, GPU optimisation][gpuopt]) | Plants are alpha-tested. Clouds near the ground are a few hundred small sprites with a cap per quality level, not a volume. Counted in 288 views, from six places and four heights in all directions: they cover the screen 0.26 times on average, and 1.8 times in the worst view. | `src/world/cloud_field.gd` |
| Smoothing edges with several samples per pixel is nearly free on chips that draw in tiles, because the samples never have to leave the chip. Arm says 1 to 2 % for 4× on its own. In 2025 it found that Godot did copy them out, and that has been mended since. ([Arm, multisampling][armms]; [Khronos sample][khrms]; [Arm on Godot][armgd]) | 4× from Medium up and 2× on Low. Grass and leaves take part, with soft instead of cut-out edges, and highlights get as wide as a surface turns within one pixel. In a slow pan at half the resolution, strong flicker fell from 2.7 to 1.0 % of all pixels. I could not measure on a phone what it costs. Godot's source marks the samples as disposable, but does not ask for memory that stays on the chip. | `src/core/quality.gd`, `shaders/lib/lit.gdshaderinc` |
| While a menu covers the screen, nobody sees the world behind it. | It is drawn once, small, as frosted glass, and then not at all until the menu closes. | `src/ui/backdrop.gd` |
| Shader compilation causes stutter. Since 4.4 the engine has ubershaders, and since 4.5 shaders can be compiled into the app. ([Godot, pipelines][pipe]; [Godot 4.5][g45]) | One small scene lists every shader. The export finds them there and compiles them into the app, and the build script fails if one is missing. The game shows the same scene once behind the loading screen, so the graphics driver has done its part before play starts. A test session that built 28 pipelines in mid-play now builds none. Setting the shadow filter throws every pipeline away, even when the value stays the same, so the game does it only when a new graphics level needs it, and never while you play. | `src/core/warmup.gd`, `tools/build_apk.sh` |
| No source but the engine's own code: Godot 4.7 never comes to its end if it is told to quit while shaders are still being built. It asks its worker threads once whether they are done, and those that said "not yet" are not asked again. ([worker_thread_pool.cpp][pool]) | Whoever opened the game and left at once would have looked at a frozen picture. Now the game stops everything first and waits until the last shader is through. The test suite does just that: start the real game, press Back. | `Warmup.quit()`, `tests/leave.gd` |
| No source, but measured here: reading files in the middle of play, and doing a lot of work in one frame out of ten, is felt as stutter even when the average is fine. | The 25 MB that the ground of a world is painted with come in on a thread of their own, together with its heights, while the world is still far away. Sounds, icons, models and plants are read while the title is showing. The search for the rocks and plants in reach goes on for a few rows per frame. On the build machine a step of the game takes 1 ms, and 999 of 1000 take less than 4. | `src/core/stock.gd`, `World.paints()`, `src/world/scatter.gd` |
| The driver of the newest Snapdragon chips (Adreno 830 and 840, in the Galaxy S25 and S26) now and then reads one picture with the filter and wrap settings of another one. In another Godot game blocks of sunlit ground flickered into shadow. ([measured on such a phone][adr1], [and the rest of it][adr2]; [a similar report][adr3]) | There is nothing to mix up: all textures are read with the same settings, and a test keeps it that way. Godot reads shadow maps with settings of their own, so the build adds a second way to read them, and the game uses it on those chips only. In my test pictures of all seven landing sites both ways give the same shadows, pixel for pixel. Mipmaps and slopes are worked out before the first branch of a shader, because the language promises nothing for them inside one. **A precaution:** I had no such phone to try it on. | `tools/patch_engine.py`, `src/core/quality.gd`, `look_around()` in `shaders/lib/terrain.gdshaderinc` |
| Games that ignore heat get throttled by the phone. Android can say how close it is. Lower the load early and gently, and let people turn that off. ([ADPF][adpf]; [best practices][adpfbp]) | A governor watches frame time and Android's thermal headroom. Render resolution gives way first, in small steps, then the quality level. The new level keeps the resolution the old one had come down to, and has to earn more. Picking a level in the settings switches the automatic part off. | `src/core/quality.gd` |
| Averages hide what is felt. Look at the slowest 5 %, at the heat, and at shaders that are built late. (a review of this game) | Every frame of play is counted by place and by what the player does. *Settings → Speed* copies the table, so that anybody with a phone can send one. | `src/core/gauge.gd` |
| No source, only a worry: drivers differ, and I could not try a real one. The graphics level is remembered, so a driver that dies of it would kill the game at every start, and nobody could get to the settings. | The game writes down what it is about to try and crosses it out after twelve good seconds, or when the player leaves in the usual way. After two failed starts in a row, or one right after a new choice in the settings, it goes one level down by itself and says so on the title screen. | `src/core/quality.gd` |
| Outside the US, China and Japan the Galaxy S26 and S26+ have Samsung's own chip with Xclipse graphics. ([SammyFans][s26]) I looked for reports of trouble between it and Godot and found none. | Nothing special, and nothing I could try. It starts on High, like the Snapdragon phones. | `src/core/quality.gd` |
| Without Vulkan Godot turns to OpenGL. That promises 16 pictures per shader, and the ground uses about 20. | The game says so and closes, instead of showing a world without a ground. | `src/main.gd` |
| New apps for Android 15 and later must support 16 KB memory pages. ([Godot 4.5][g45]; [Android export][gexp]) | The build script checks the alignment. | `tools/build_apk.sh` |

Two costs I took on purpose: glow and resolution scaling each stop the last pass from being merged with the main one.
Glow is what makes the sun and the engines feel hot, and scaling is the strongest lever for heat.

I found no solid numbers for how many vertices or how much overdraw a 2026 phone can take, so those budgets are
conservative guesses. They need measuring on real phones.

## 2. Planets you can land on

**One mesh from walking to orbit.** [Geometry clipmaps][gems] (Losasso and Hoppe; the GPU version by Asirvatham and
Hoppe) keep a set of nested grids centred on the viewer. [Spherical clipmaps][sclip] (Clasen and Hege) bend the idea
round a globe. Here up to 16 nested rings, from 0.5 m between vertices outwards, are laid on the plane under the
camera and projected onto the sphere. Every vertex works out its own height in the vertex shader, and slides onto the
coarser grid before a ring ends, so nothing pops. The CPU only moves nine blocks per ring. Nothing is streamed and no
mesh is ever rebuilt.

**Real maps first, simulation below that.** The large shapes are measured: laser altimetry of the Moon and Mars,
ETOPO for Earth, New Horizons for Pluto and so on. Such maps stop at roughly 200 m per sample at the game's scale.
Below that, three layers of tiling terrain take over. Those tiles are simulated, not just noise: valleys cut by a
stream-power erosion solver, crater populations with the right mix of sizes, wind-blown dunes, ice ridges, lava lobes,
convection cells. (`tools/pipeline/tiles.py`)

**Slopes need more bits than colours.** A low sun turns the smallest error of a slope into light and dark blocks. The usual
compression for phone textures cost up to a fifth of it, in squares of four pixels. So the slopes of the relief are kept
uncompressed, and stored as their square root, which spends the 8 bits where the ground is nearly flat.
(`tools/pipeline/tiles.py`, `shaders/lib/relief.gdshaderinc`)

**What stands in the middle distance tells you where you are.** A reviewer of this game asked for landforms one knows at a
glance, as in No Man's Sky. So wind has carved fins on Mars, basalt stands in columns on Io, and slabs of ice lie tilted
on Europa. (`tools/models/outcrops.py`) Each landing site has a picture of its own ground, too: the trodden way at
Adelaide, the boot prints around the Eagle, the wheel tracks in Jezero, the belt of basalt round the lava.
(`tools/pipeline/sitemaps.py`) Stones take the colour of the land they lie on and gather where the other mineral shows.
The ship sees these shapes as well: it flies over them, and does not land on them.

**The ground you see is the ground you stand on.** The height function exists twice, once in GLSL and once in
GDScript, and a test keeps them honest. No physics engine: worlds are thousands of kilometres of data, and a capsule
against a few dozen boxes is all the collision this game needs. (`src/world/height_field.gd`, `src/world/colliders.gd`)

**Close-up texture.** Triplanar mapping is the usual cure for stretched cliffs and costs three texture reads per map.
Inigo Quilez shows that [two are enough][iq]. The game uses that thought: the ground from above plus one side
projection, and the second one only where the ground is steep enough. The shader reads each scan at two scales
6.7 times apart, the larger one turned by a quarter.

**Corner Wang tiles.** Each corner on a tilted grid has one of sixteen colour codes. The code selects a small shift
in the scan. Adjacent tiles share both codes on their common edge, so the shifts meet. Smooth interpolation also
keeps their first derivatives continuous. The ground and outcrops use the same coordinates for colour, height,
roughness, occlusion and normals. The shader adjusts the mip footprint and the direction of the slopes together.
This adds arithmetic without additional texture reads. The elevation and collision maps stay unchanged.
See `shaders/lib/material.gdshaderinc` and the rendering test in `tests/ground.gd`.

**Numbers that big.** A 32-bit float cannot hold "two metres from the ship" and "two hundred thousand kilometres from
the sun" together. Positions are doubles (`src/astro/d3.gd`), and what is drawn is always measured from a point near
the camera. (`World.rebase`)

## 3. Air, sun and clouds

**The sky is computed, not painted.** [Hillaire's 2020 method][hill] (used in Unreal Engine, and shown running from an
iPhone 6s up) replaces big look-up tables with a few tiny ones: how much sunlight gets through, and a good
approximation of light that scatters many times. The air of a world never changes during a game, so I bake those
tables on a computer, a few kilobytes per world. On the phone each vertex of a sky dome marches through the air in 20
steps, and every ground vertex does 4 to 8 for the haze in front of it. ([slides][hills]; [pl-sky][plsky] helped to
check details)

What that buys: noon, sunset, the thin blue line from orbit and the colour of the light on the ship all come from the
same tables. Mars gets its butterscotch day and the pale blue glow round its setting sun, Titan its orange murk, from
their own dust and haze values. (`shaders/lib/atmo.gdshaderinc`, `tools/pipeline/atmosphere.py`,
`data/atmospheres.json`)

**Exposure works like an eye.** It opens in the dark, and closes a little when the player looks into a low sun, because
otherwise the best part of a sunset burns out to white. On Mars it does so at any hour, because dust makes a wide
glow around the sun there. (`World.update_view`)

**The shade of a mountain.** Shadow maps are for the ship and what stands around it. The shade of a crater wall is
kilometres long and reaches far beyond them. So the graphics chip draws a small picture of the land from above that
says for every place *how high the shade reaches there*, instead of how light it is. Whoever knows its own height knows
the rest: the rock at the foot of the wall is dark while the ridge is in the sun, and a tower catches the morning at its
top first. That height changes smoothly from place to place even where the shade has a sharp edge, which is why coarse
pixels still draw a clear line. The Witcher 3 stores its terrain shadows as such a height, too ([slides][witch]; I
could only read an excerpt).

There are five of these pictures, each showing four times as much as the one before, out to 24 km. Their pixels keep
their places on the ground while the camera moves, so no edge crawls along with it. For each pixel the chip walks over
the height function towards the sun, up to 9 km far, in steps that grow, and longer ones where the land lies far below
the ray. Every twentieth of a second one of the five is drawn anew, because the sun moves. I compared this with a search
in tiny steps for every single vertex: on Mars, the steepest place in the game, one pixel of the ground in 170 comes out
different, on the other worlds not one in 500. Ship and astronaut make the same search on the processor, a few steps
per frame, and the touch test compares the two on the phone. (`shaders/lib/relief.gdshaderinc`,
`shaders/lib/sunmap.gdshaderinc`, `src/world/sun_map.gd`, `World.Spot`)

**Clouds.** Volumetric clouds are out of reach for a phone that should not get hot. Instead each cumulus is grown on a
computer, lit from six sides and saved as a sprite. The game mixes the six light maps by the direction of the sun, so
the same sprite works at noon, at dusk and against the light. They gather in banks with open sky between them, because an
even sprinkle looks like a pattern. From high up a flat layer made from a real cloud map takes over.
(`tools/pipeline/cumulus.py`, `src/world/cloud_field.gd`)

**Worlds without a ground.** The cloud tops of Jupiter, Saturn, Uranus and Neptune are a landscape of their own, made with the
same rings as the ground of other worlds, but softly lit, with mist in the hollows. One can sink into them. Inside, the
fog is as bright as the clouds look from above, and shreds of it rush past, because without them nothing would tell
that the ship moves. (`shaders/terrain_gas.gdshader`, `src/fx/wisps.gd`)

**Night on Earth.** From orbit the city lights are a satellite picture. Closer, where one pixel of it would cover a
whole field, it breaks up into street lamps that are worked out in the shader. A lamp smaller than a screen pixel is
drawn a pixel wide and dimmer, so nothing flickers. (`city_lights()` in `shaders/terrain_earth.gdshader`)

**A volcano on the horizon.** Io's plumes are fountains without air: every grain flies a parabola, and where the
parabolas pile up they form an umbrella. The dust leaves the ground at [about 0.5 km/s in the small ones and 1 km/s in
the big ones][plume], which in Io's gravity means some 70 and 280 km up. A script follows 24 million grains and adds
them up along the line of sight. The result is one picture of 12 kilobytes on one flat rectangle that turns with the
camera, lit in the shader. (`tools/pipeline/plume.py`, `shaders/plume.gdshader`)

**Dusty worlds without air** use the Lommel-Seeliger law and a small opposition surge instead of plain Lambert
shading. That is why the full Moon looks flat like a disc and not like a ball. (`light()` in
`shaders/lib/terrain.gdshaderinc`)

**Footprints.** The Moon keeps them, so the game does too, on every dusty or icy world: 220 small rectangles, the
oldest one becoming the newest. Each works out a sunken sole with a little wall round it and draws only the shadow
that relief throws, so it fits any ground in any light. (`shaders/footprint.gdshader`)

## 4. Two thumbs

| What the source says | What the game does |
|---|---|
| A floating stick is more comfortable, a fixed one easier to find. A mix of both is common: it rests in one place and jumps to wherever the thumb lands. Keep it to the left part of the screen. ([joystick design][joy], blog; [usability of dual sticks][dual], 2010) | Exactly that mix, on the left 45 %. The right side is for looking around. |
| Use a dead zone and start from zero behind it, so there is no jump. ([joystick design][joy], blog) | Yes, 13 %. |
| Apple asks for controls near the thumbs, and for sound and touch feedback with a visible pressed state. ([Apple][applectl]) | The action buttons sit in a fan around the right thumb and react a little beyond their edge. Every one covers at least 48 dp, Android's own minimum, on a 6.7-inch phone. Every press moves, clicks and buzzes. A test measures every button on every screen. |
| Lifting a thumb must not throw the view around. ([Android][padpit]) | A lifted finger ends the movement. No momentum. |
| One thing per screen should come first, and nothing should be there that is not needed right now. Beginners put far too much on the screen. ([Epic, for Fortnite on phones][epic]; [an art director's list][hud7], blog) | One line says where to go next. Speed and height only appear in flight, oxygen only where there is no air, and the names of other worlds only once the ship is up. There are no boxes over the view: words carry a soft shade of their own instead. One typeface, one colour for what the story needs next. |
| Buttons for every moment belong where the thumbs are; what is needed now and then may be further off. ([The thumb zone][thumb]) | Map and menu are the only two at the top. Everything else is within reach of the thumbs, and four sizes suit small and large hands. |
| Android takes a swipe from the edge of the screen for Back. An app may exclude parts of the edge, and all of it while the navigation bar is hidden. ([Android][edges]) | During play the edges belong to the thumbs. In menus they belong to Android again, so Back closes them. (`src/core/phone.gd`) |

Every button shows only when it can do something. What the story needs next glows orange.

## 5. Flying and landing

I found no talk or article by Hello Games about how the ship in No Man's Sky is steered, so this part rests on player
guides, forum threads, one prototype, and on how real landers do it.

* Players like the [one-button landing][nms] and that they stay in the ship afterwards to look around. They complain
  that a landing cannot be called off, and that the ship cannot hover.
  So: Land brings the ship down by itself, to the pad if there is one near, else to the nearest level ground. On the
  way down the same button says Stop, and pushing the lever up takes the ship back too. With the lever at zero the ship
  simply hangs there.
* Landing by hand is fun once and tiresome the fiftieth time ([a designer of Star Control][starc]), and coming down
  vertically is hard without help ([VTOL VR][vtol]). For pilots of real jets, an aid for the last metres
  [made the work lighter][aid].
  So nobody has to steer. But whoever wants to can: the stick moves the spot, and a ring on the ground shows it.
* Apollo's computer chose its thrust so that place, speed and tilt came out right together at the end, wherever the
  descent began ([Klumpp][klumpp]; I read about it in excerpts only).
  This ship does something simpler with the same effect. For every distance that is left there is one right speed, and the
  ship is pushed towards it with a force it could really have. So nothing ever jumps. It brakes with its nose up, leans
  into the turn, sinks through the last metres ever slower, and touches the ground at 1.25 m/s. It looks 5.5 seconds
  ahead and rises before a ridge instead of at it. If Land is pressed in the middle of a dive, it pulls out as hard as the
  height that is left demands. (`src/ship/touchdown.gd`)
* Take-off is the same the other way round: the engines run up, the ship rises off its legs, and only when it is clear of
  all that stands around do the main engines throw it forward. (`src/ship/liftoff.gd`)
* There is one set of rules for where the ship may stand: dry, cold, level under all three legs, room for the wings, and a
  place beside the door. Landing, calling the ship, loading a save and being rescued all ask the same rules, so none of them
  can put anybody into lava. (`src/ship/footing.gd`)
* Every flight is tried out in the tests: from the pad of one world to the pad of the next, through all 18, with a walk on each.
  Coming in from twelve directions, the hardest pull on the way down is 5 to 9 g, on Enceladus 13. Nobody faints in a game,
  but the camera has to stay calm, and that is checked as well.
* A [landing prototype][star] levels the ship when the stick is let go. So does this one, and it can be switched off.
* Drive is one tap: the ship turns, speeds up, crosses the solar system in half a minute to a little over one and slows down in
  front of the destination. The map says beforehand how long it will take. Tap again to stop anywhere on the way.

## 6. The first minutes

* Start with the best thing you have. ([Unity][unity])
  The game opens on your feet at the base with the ship standing there. No menu to learn, no text wall.
* Teach the core loop one step at a time, with less help each time. ([Apple][appleonb])
  Walk, scan, mine, jetpack, board, take off, five rings: one verb each, all needed again on the Moon, where nobody
  points at the buttons any more.
* Say why, not only how. ([Roblox][roblox])
  Every step comes with a line or two from Mission Control or from the ship, who both want something.
* Do not drown people. ([Unity][unity])
  One goal on screen at any time.
* Arrive somewhere. (the same reviewer, who asked for natural alignments and for silence while one looks)
  Whoever steps out on a new world looks at Jupiter over the ice, or at Saturn, or at Pluto, for four seconds, if it stands
  low enough in the sky to share a picture with the ground. The radio waits and the interface steps back. The first touch
  ends it. (`src/play/vista.gd`)

These are guides by platform and engine companies. I found no independent study of the famous "first 60 seconds".

## 7. Making it feel good

* Steve Swink's [principles][swink] and a [survey of game feel][feel] agree that the response to an input should be
  immediate, continuous and slightly exaggerated.
  The ship banks further than it turns, the camera lags behind, and the engine sound, the flame and the field of view
  follow the lever.
* Field of view is the cheapest way to show speed (blogs). It opens from 51° at rest to 60° at full speed, 8° more with
  boost, and 72° in the drive.
* Weight shows at the ends of a movement. The legs of the ship have springs, dust rolls away from the lift engines and grows
  with every metre less, the engines burn low close to the ground, and the camera turns to a level view from the side, where
  the height that is left can be judged.
* Continuous also means that nothing leaps. The camera eases into every new distance and direction, rises before a ridge
  gets in its way, and holds a steady field of view throughout a long boost. The old tank made the camera switch
  364 times in 14 seconds when held at empty. Boost now runs continuously for as long as the pilot holds it.
* Easing has two ends. The usual one-line lag filter arrives gently and starts at full speed: at take-off the view turned
  at 71° a second from one frame to the next. Now it follows like a weight on a damped spring, and the same step is 9°.
  The tests watch every frame of a flight for such jerks. (`CameraRig.Soft`)
* The interface follows the same rule. On foot, parked, in the air and under way the buttons are not the same ones: what goes
  keeps its place, its colour and its words until it has faded, and only then the next set comes up. While the ship takes off
  or lands there are no marks in the picture at all. A watcher (`src/dev/tidy.gd`) looks over the shoulders of the bots that
  play the whole story and reports every button that lies on another, every mark that leaps and every word that is cut off.
* Shake sparingly, for things that move air or ground (blogs). Entry heat, hard landings, collisions, the gate.
  It can be switched off, as can vibration.

## Sources

Rendering: [Godot renderers][grend] · [Godot rendering architecture][arch] · [Godot GPU optimisation][gpuopt] ·
[Godot shader pipelines][pipe] · [Godot 4.5][g45] · [Godot 4.6][g46] · [Godot 4.7][g47] · [Godot on Vulkan, Android Developers][gvk] ·
[Godot Android export][gexp] · [Godot's worker threads][pool] · [Arm: mobile best practices, Vulkanised 2025][arm25] · [Arm: load and store][armls] ·
[Arm: multisampling][armms] · [Khronos: multisampling][khrms] · [Arm: optimising Godot scenes][armgd] ·
[Vulkan guide: tile-based rendering][tbr] · [Qualcomm: tiling][qcom] · [Flicker on Adreno 840, measured][adr1] · [second part][adr2] ·
[Flicker on Adreno 830][adr3] · [Chips of the Galaxy S26, SammyFans][s26] · [ADPF][adpf] · [ADPF best practices][adpfbp]

Planets and sky: [Geometry clipmaps, GPU Gems 2][gems] · [Spherical clipmaps][sclip] · [Biplanar mapping][iq] ·
[Triplanar mapping][tri] · [Terrain of The Witcher 3, GDC 2014][witch] · [Hillaire 2020][hill] · [slides][hills] · [pl-sky][plsky] · [Plumes on Io, USGS][plume]

Play: [Apple: game controls][applectl] · [Apple: onboarding][appleonb] · [Android: controller pitfalls][padpit] · [Android: claiming the edges][edges] ·
[Virtual dual sticks][dual] · [Virtual joystick design][joy] · [Unity: first-time experience][unity] ·
[Roblox: onboarding][roblox] · [Swink: virtual sensation][swink] · [Game feel survey][feel] ·
[Landing in No Man's Sky][nms] · [Starship Landings][star] · [Star Control: landing sequence][starc] · [VTOL VR, an interview][vtol] ·
[A landing aid for vertical landings][aid] · [Apollo descent guidance][klumpp] · [Epic: designing for mobile][epic] · [The thumb zone][thumb] ·
[Seven mistakes with a HUD][hud7]

Where the maps, scans and fonts come from is in [assets/LICENSES.md](../assets/LICENSES.md).

[arch]: https://docs.godotengine.org/en/4.7/engine_details/architecture/internal_rendering_architecture.html
[grend]: https://docs.godotengine.org/en/4.7/tutorials/rendering/renderers.html
[gpuopt]: https://docs.godotengine.org/en/4.7/tutorials/performance/gpu_optimization.html
[pipe]: https://docs.godotengine.org/en/4.7/tutorials/performance/pipeline_compilations.html
[g45]: https://godotengine.org/releases/4.5/
[g46]: https://godotengine.org/releases/4.6/
[g47]: https://godotengine.org/releases/4.7/
[gvk]: https://developer.android.com/stories/games/godot-vulkan
[gexp]: https://docs.godotengine.org/en/4.7/tutorials/export/exporting_for_android.html
[pool]: https://raw.githubusercontent.com/godotengine/godot/4.7.2-stable/core/object/worker_thread_pool.cpp
[arm25]: https://www.vulkan.org/user/pages/09.events/vulkanised-2025/T18-Pete-Harris-Arm-MobileBestPractices.pdf
[armms]: https://arm-software.github.io/vulkan-sdk/multisampling.html
[khrms]: https://docs.vulkan.org/samples/latest/samples/performance/msaa/README.html
[armgd]: https://developer.arm.com/community/arm-community-blogs/b/mobile-graphics-and-gaming-blog/posts/optimizing-3d-scenes-in-godot-on-arm-gpus
[armls]: https://developer.arm.com/community/arm-community-blogs/b/mobile-graphics-and-gaming-blog/posts/picking-the-most-efficient-load-store-operations
[tbr]: https://docs.vulkan.org/guide/latest/tile_based_rendering_best_practices.html
[adr1]: https://github.com/randomboygh/cloeverden/pull/1761
[adr2]: https://github.com/randomboygh/cloeverden/pull/1766
[adr3]: https://github.com/ORQWA/ORQWA/pull/771
[s26]: https://www.sammyfans.com/2026/02/25/galaxy-s26-series-how-samsung-chooses-snapdragon-or-exynos/
[qcom]: https://developer.qualcomm.com/sites/default/files/docs/adreno-gpu/snapdragon-game-toolkit/gdg/gpu/best_practices_tiling.html
[adpf]: https://developer.android.com/games/optimize/adpf
[adpfbp]: https://developer.android.com/games/optimize/adpf/best-practices-adpf
[gems]: https://developer.nvidia.com/gpugems/GPUGems2/gpugems2_chapter02.html
[sclip]: https://diglib.eg.org/items/7b198898-fef4-4d95-9e5b-2141938ad59b/full
[iq]: https://iquilezles.org/articles/biplanar
[tri]: https://catlikecoding.com/unity/tutorials/advanced-rendering/triplanar-mapping/
[witch]: https://es.scribd.com/document/369764097/Gollent-Marcin-Landscape-Creation-And
[hill]: https://diglib.eg.org/items/8a3e5350-18b3-46bd-9274-3add5af88c75/full
[hills]: https://blog.selfshadow.com/publications/s2020-shading-course/hillaire/s2020_pbs_hillaire_slides.pdf
[plsky]: https://github.com/hoffstadt/pl-sky
[plume]: https://pubs.usgs.gov/publication/70011210
[applectl]: https://developer.apple.com/design/human-interface-guidelines/game-controls.md
[appleonb]: https://developer.apple.com/app-store/onboarding-for-games/
[padpit]: https://developer.android.com/games/sdk/game-controller/common-pitfalls
[edges]: https://developer.android.com/reference/android/view/View#setSystemGestureExclusionRects(java.util.List%3Candroid.graphics.Rect%3E)
[dual]: https://gamedeveloper.com/design/virtual-dual-stick-controls-usability
[joy]: https://abratabia.com/game-controls/virtual-joystick.php
[unity]: https://unity.com/how-to/10-first-time-user-experience-tips-games
[roblox]: https://create.roblox.com/docs/en-us/production/game-design/onboarding
[swink]: https://www.gamedeveloper.com/design/principles-of-virtual-sensation
[feel]: https://arxiv.org/pdf/2011.09201
[nms]: https://www.gameskinny.com/tips/how-to-land-in-no-mans-sky/
[star]: https://why485.itch.io/starship-landings
[starc]: https://www.stardock.com/games/starcontrol/article/478380/june-update-landing-sequence
[vtol]: https://www.roadtovr.com/vtol-vr-hands-on-developer-interview-paolo-encarnacion/2/?amp=1
[aid]: https://core.ac.uk/download/4402692.pdf
[klumpp]: https://www.nasa.gov/wp-content/uploads/static/history/alsj/ApolloDescentGuidnce.pdf
[epic]: https://dev.epicgames.com/documentation/fortnite/designing-for-mobile-in-fortnite
[thumb]: https://www.smashingmagazine.com/2016/09/the-thumb-zone-designing-for-mobile-users
[hud7]: https://bootcamp.uxdesign.cc/7-obvious-beginner-mistakes-with-your-games-hud-from-a-ui-ux-art-director-d852e255184a
