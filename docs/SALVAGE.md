# Salvage · The Silent Freighter

Solar Horizon 1.4.0, Android build 11. The local `codex/salvage` branch continues [Orbital](ORBITAL.md) at `2c00dd0`. The [roadmap](ROADMAP.md) describes future chapters.

| Final approach | Partial recovery |
| --- | --- |
| ![The broken solar array above Mars](meridian.jpg) | ![Orbital log after interrupting the cut](orbital-log.jpg) |

## Playing the mission

1. Visit AURORA and bring Kestrel home in **Last light**. If you did this in 1.3.0, go straight to the middle desk in Flight Control. Tap **Briefing**.
2. The first Drive upgrade opens the Mars route. If you have it, accepting the contract plots the wreck. You can also choose **Map → Mars → Meridian wreck** or use **Journey → Expeditions → Orbital log**. The regular Mars route still leads to Jezero.
3. Board Horizon, undock, engage Drive and tap **Dock** at the wreck. Step out onto the freight lift and use **Read log** at the registry panel.
4. Compare the gauge above each hatch with the flight record. The cutting tool has a pressure interlock. Hold **Cut**, F or RT. Both the gauge on the button and the glowing seam on the hatch remember progress if you stop.
5. Wait for the hatch to retract, then **Recover** the traffic relay. Board and undock. Follow the return course to AURORA, go to the centre desk and tap **Install**. Check the display above the desk and read Vale's last message.

The log remains available after installation. The six field expeditions, their paint rewards and the campaign keep their own progress.

## Save and rendering notes

* `GameState.meridian` holds a single stage and the elapsed cut in seconds. A missing record means an intact wreck. The stage determines the open hatch, empty mount, protected cargo and installed relay. These cannot drift apart through inventory purchases. A successful interaction saves each handoff. A partial cut triggers a save on release.
* `OrbitalDock` supplies the body-relative navigation target, approach lane, berth and swept collision checks. The IDs `aurora` and `meridian` map to Earth and Mars. The selected orbital destination and the current berth are separate save fields. Saves retain the old `aurora_route` reader. Docking does not count as landing at Jezero.
* Meridian stays above 74.8° E, 16° N at 9,600 game metres. The deck, pressure cabinets and bridge use simple collision volumes. Loose debris is scenery. The suit receives oxygen on the deck and magnetic boots keep the player on it. The damaged array and debris do not simulate orbital drift.
* The Blender [generators](BUILD.md) share a palette and batched geometry. Meridian has five meshes and 26,231 triangles. The hatch, cut line and relay are separate so only their transforms and visibility change. The restored AURORA board has a moving route indicator. It illustrates the connection, with no simulated traffic behind it.
* The controller and touch prompts share action checks. `READ LOG` identifies the wreck, the existing mining input drives the cutter, and `RECOVER` only appears after the hatch finishes moving. A wrong choice costs no cargo or health.

## Checks

The full Godot 4.7.2 run passed import, 3,917 gameplay and resource checks, 84 simulated touch checks and all eight campaign bot segments. All 18 pad-to-pad flights passed. The test counts include 19 salvage state checks, 33 freighter round-trip checks and the 32 original Orbital checks. No failures were reported.

Run with Godot 4.7.2 from the project root. The test profile keeps test saves apart from a player's journey.

```sh
export XDG_DATA_HOME="$(mktemp -d)"
bash tools/check.sh import
for group in salvage freighter orbital frontiers saves; do
    godot --headless --path . --script res://tests/run_tests.gd -- only="$group" || exit 1
done
godot --headless --path . --fixed-fps 60 res://src/dev/touchtest.tscn -- part=7
bash tools/check.sh play
```

The salvage group checks legal transitions, damaged data, partial cuts and duplicate rewards. The freighter group flies both legs, walks the decks, tries the sealed hatch, saves during a cut, reloads with cargo and checks the restored display after another reload. The touch run tests opening both map routes and holding, releasing and resuming Cut. The test places the astronaut beside each panel to exercise the actual buttons. The gameplay test covers movement between them.

Two saves written by the 1.3.0 game were opened in 1.4.0. A selected AURORA route retained the expedition, paint and titanium. A second save was taken with four seconds left before Kestrel reached its clamps. The rescue resumed, awarded three titanium once, offered Vale's briefing and preserved the new Meridian course through the next reload.

## Next visit

The last transmission points to Meridian's escape pod. Start with two bearings, one from the restored route board and one from the empty relay mount. Let the player triangulate the pod, hear the captain's side of the story and decide where to take the survivors. Keep the cut hatch and restored display visible on return visits. Give any branch an explicit consequence and test both outcomes before adding the next ship.

Before expanding the debris field, profile a real Android device with the wreck, ship and disembarking astronaut in view. Check thermal behaviour, the reach of the Cut button, hatch lettering and the readability of the orbital log on a narrow display.

## Build and visual checks

The Android test APK uses the previous package ID `com.solarhorizon.game` and signing certificate. The 388,015,340-byte file is 598,693 bytes larger than 1.3.0. APK signature schemes v2 and v3, 16 KiB alignment and archive integrity passed. The packaged files include both orbital scenes and their compiled scripts. Android's resource tool reports the same unused themed icon reference as in 1.3.0. The launcher points to the regular icon. Installation and frame times on a physical phone remain untested.

The screenshots are from the running game at 1280 × 720 using Godot's Mobile renderer with software Vulkan on Linux. Draw counts cover the whole frame.

| View | Draw calls | Triangles |
| --- | ---: | ---: |
| Meridian on approach | 129 | 148,161 |
| Registry panel | 115 | 164,004 |
| Two pressure gauges | 121 | 164,797 |
| Cutting, side view | 139 | 168,032 |
| Open mount, side view | 124 | 163,122 |
| Orbital log | 59 | 3,156 |
