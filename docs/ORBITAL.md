# Orbital field notes

Work starts from 1.2.4 at `93e7679` on `codex/orbital`. [Expansion roadmap](ROADMAP.md)

The starting build includes persistent expedition routes and field notes, hold-to-accelerate flight, free warp outside the atmosphere, lighter eucalyptus groves, lossless APK compaction and a cockpit with side windows. The flight camera holds the selected angle. The crosshair, H and right stick click ease it forward.

## Decisions to preserve

* Keep manual flight available, including after an aborted approach. Keep atmospheric pads and orbital berths distinct even though both belong to Earth.
* Keep the 43-step campaign and six field expeditions usable on existing saves. The optional station visit should survive leaving the app and award each rescue once.
* Keep the Android package ID and test signer for in-place updates. Ship asset sources alongside imported models. Run the touch suite, story bots and visual captures as well as gameplay tests.

## Playable in 1.3.0, Android build 10

Use **Map → Earth → AURORA Station** from Adelaide or another world. Any ship that can fly can visit. Drive lines up with the approach lights, then gives you the controls. **Dock** starts guided capture. **Stop** lets you break away until the final metres. On the deck, **Exit ship** leads to the Flight Control entrance. **Board → Undock** sends Horizon back out along the approach lane.

| Approach from the pilot's seat | Flight Control |
| --- | --- |
| ![AURORA through the cockpit glass](aurora-cockpit.jpg) | ![The control room overlooks the wheel](aurora-gallery.jpg) |

### Last light

An optional rescue begins at the central desk. Pilot Vale can still flash the lamp on Kestrel. The player matches the transmission to one of two consoles. The number of strips, printed numerals, dialogue and Codex entry carry the clue independently of colour. A wrong answer gives a hint and leaves the pilot in reach.

Linking the rescue circuit brings the capsule to its clamps outside the starboard window over eight seconds. Vale radios back, the Codex records Kestrel and three titanium arrive together. Revisit the gallery to see Kestrel at its berth. The entire visit is a short introduction to orbital travel. The longer freighter investigation is planned separately.

### Design and implementation

* `src/sites/aurora.gd` anchors the stationary spine at 137.35° E, 35.7° S, 16,000 game metres above Earth. Earth uses 1:50 scale. This gives the view from roughly 800 km. The berth stays above South Australia as Earth rotates. Only the habitat ring spins independently. Simulated orbital mechanics remain future work.
* The guided approach and the marker share a body-space target. The approach lane extends 650 m from the pad, above 9 m, within 220 m either side and down to 5 m behind the centreline. At 70 m/s or slower the ship can dock. The camera pulls back nearby, the speed display switches to m/s and hover preserves the pilot's pitch. Normal flight resumes outside the station.
* Coarse swept boxes protect the deck, gallery, main spine, ring and arrays in manual flight. Thin struts, moving spokes and the rescue boat are visual details. Ship capture uses the existing landing controller with a fixed target. Walking uses separate deck, console, wall and window colliders. Magnetic boots disable jumping on the deck.
* `tools/models/aurora.py` generates five meshes with 25,837 triangles in total. Lettering, pressure ribs, floor grilles and signal strips share the existing prop material. Vertex occlusion and local ambient fill keep the gallery visible in shadow. No additional shadow maps or texture downloads are required. See [build instructions](BUILD.md) to regenerate the model.
* AURORA uses a route ID distinct from Earth's landing pad. Saves may carry `ship.aurora_route`, `ship.berth` and `ship.rescue_left`. Old saves omit these. The Codex entries `aurora`, `mayday` and `kestrel` record discovery and quest progress. The last entry guards the one-time reward. The campaign and expedition step numbers remain unchanged.

### Repeatable checks

Run from the project root with Godot 4.7.2. Use a separate profile for test saves.

```sh
export XDG_DATA_HOME="$(mktemp -d)"
bash tools/check.sh import
godot --headless --path . --script res://tests/run_tests.gd -- only=orbital
godot --headless --path . --fixed-fps 60 res://src/dev/touchtest.tscn -- part=7
bash tools/check.sh play
```

The orbital test drives from Adelaide, aborts and retries capture, walks through the doorway under normal input, reloads at the desk, tries both channels and reloads during the rescue. It verifies a single reward, returns to Adelaide, flies to the Moon and approaches the station again. It also checks the deck at high closing speed and the pilot's ability to fly away. The touch test uses the map and flight buttons through disembarkation, then positions the astronaut by the desk to test **Listen**.

### Session verification

Godot 4.7.2 passed the full import, 3,850 automated checks including 32 orbital checks, 73 simulated touch checks and all eight campaign bot segments. The campaign was played both directly and with detours, interrupted saves and unexpected spending. The 18-world flight tour also passed. These checks ran on Linux.

A save created by 1.2.4 at the Moon travel step loaded in 1.3.0 with the Moon course, selected Earth expedition, paint and 17 titanium intact. After switching to AURORA, a second save and reload kept both the new route and the selected expedition.

The screenshots above are from Godot's Mobile renderer using Vulkan and llvmpipe at 1280 × 720. The approach was checked from both camera positions. A second pass checked the deck lights and gallery on Earth's night side.

| View | Draw calls | Triangles |
| --- | ---: | ---: |
| Chase approach, daylight | 118 | 132,305 |
| Cockpit approach, daylight | 111 | 105,699 |
| Outside Flight Control | 108 | 218,085 |
| Inside Flight Control | 101 | 152,984 |
| Kestrel secured | 104 | 162,434 |
| Chase approach, eclipse | 117 | 107,347 |
| Inside Flight Control, eclipse | 98 | 95,897 |

These are whole-frame counts. Android frame times, touch comfort and sustained thermal performance still need measurement on hardware.

The compressed Android test APK is 387,416,647 bytes, up 561,503 bytes from 1.2.4. Both use package `com.solarhorizon.game` and the same test signing certificate. Build 10 passed v2 and v3 signature checks, 16 KiB alignment and archive integrity checks. The station scene and script are present in the package. Both APKs report the same Android template warning about the unused themed icon resource. The launcher references `icon.xml`.

### Next increment

1. On a phone, try a fresh journey and an updated save. Approach from Earth and the Moon. Check the station against bright clouds, in eclipse and through the cockpit windows. Try a slow manual approach from the side, break off, return and dock. Report frame times and the smallest readable control size.
2. Give Vale a follow-up report about a lost freighter. Add a single optional route from Flight Control to a debris field above Mars. The player should use a torn registry panel to identify the hull, then find a safe cutting point from the depressurisation pattern. Give an accessible visual hint after a failed cut. Leave the longer branching investigation for a later visit.
3. Keep the first salvage reward specific. Recover a damaged relay and fit it in Flight Control to restore the missing traffic display. Returning to the wreck should show the cut hatch and empty mount. Test quitting before cutting, after taking the relay and after installation. Preserve the part through emergency recall, with no second payout.
4. Reuse the approach and deck tests for another anchor before generalising the station code. Add a stable wreck identifier and save its condition with the inventory change. Defer fleet-wide cargo limits and moving orbital rendezvous until the first round trip works.
