# Beyond the Signal

Solar Horizon begins in Adelaide. A stranger has repaired a human probe, returned it to Pluto and left the gate open. The next chapters ask what kind of neighbour we will be. Keep the familiar geography, the physical journey from ground to space, and the pleasure of finding the answer yourself.

The first three playable increments are documented in [Orbital](ORBITAL.md), [Salvage](SALVAGE.md) and [Living Worlds](LIVING_WORLDS.md). The first trip to Meridian starts the freighter investigation. Its escape pod, crew and branching decisions are planned for later chapters.

## Release sequence

| Milestone | Player experience | First playable increment |
| --- | --- | --- |
| 1.3 Orbital | A second home in Earth orbit | Plot AURORA, approach its rotating habitat, dock, walk into Flight Control, bring a stranded pilot home and depart. |
| 1.4 Salvage | Recover equipment and discover how it got there | Track debris, cut a safe access path into a wreck and bring a recovered part to the station. Revisit the same stripped hull later. |
| 1.5 Living Worlds | Recognise a place from its weather and geology | Fly through a Martian dust front and land in its lee. The same moving front drives visibility, light, sound and exposed tracks. |
| 1.6 Fleet | Own and outfit ships with different purposes | Restore a second ship, fly it from the same berth and swap back with cargo, upgrades and paint intact. |
| 1.7 Lost Signals | Reconstruct the history of the fleet | A branching rescue with a persistent outcome at the station. |
| 2.0 Beyond the Signal | Answer the invitation through Pluto's gate | Make one complete return journey to another star with a discovery that changes something back in Sol. |

## AURORA

Start with a single readable berth, a control room and views of Earth through the structure. Keep the approach legible in daylight and eclipse. The pilot can take the final approach by hand or use assistance. Let them look sideways all the way in. Give docking a sound sequence of its own, from clearance to the clunk of latches and the quiet of the deck.

Grow the hub as the player restores its services. Add a research lab, shipyard, trading terminal, mission board, observation gallery and quarters with artifacts the player actually recovered. Show arriving and departing traffic, including ships rescued in previous missions. Let the habitat rotate around a fixed docking spine. Moving orbital rendezvous needs relative velocity, time advancement, collision and save tests before replacing a fixed Earth-relative berth.

## Designing missions

Give each journey a question, a physical clue, an action the player learns, and a consequence they can see later. Put the destination of an investigation on the map and let the player work out the answer there. Offer stronger hints after a failed attempt. No vital clue should depend on colour or audio alone. Allow interruptions, revisiting sites out of order and leaving a mission to explore. Avoid making the campaign wait for an optional contract.

* **The Silent Freighter** (target 35–50 minutes). AURORA reports a late ship. Follow its debris past Mars, match velocity and secure magnetic clamps. Walk the failing corridors, reroute power to two of three compartments and reconstruct the captain's last decision. A pod is bound for Phobos. Divert the remaining power to its beacon or to preserving the unidentified cargo. Make the tradeoff clear beforehand. Return visits, crew dialogue and later research reflect the choice.
* **Beneath Europa.** Use the existing borehole as a baseline. Place seismic receivers on opposite sides of a moving fracture and find the silhouette below the ice.
* **The Last Transmission.** Compare bearings from three moons. A deliberate false return only becomes obvious when seen from the third.
* **Ghosts of Adelaide.** Follow the night shift's timestamps back to decommissioned Horizon facilities. Rebuild a flight recorder and decide who receives the record.
* **The Rings of Silence.** Navigate gaps in Saturn's rings by watching the shadows of large fragments. Bring a silent expedition back through the path you found.
* **A Second Sunrise.** Restore a habitat's power by lining up its arrays and managing a limited reserve through eclipse. Make recovery possible after a missed window.
* **The Forgotten Fleet.** Identify a repairable hull among derelicts by inspecting pressurisation, frame and engine damage. Fly it out under its own power.
* **The Other Side.** Follow the repaired probe's trail beyond Pluto. Carry a reply, then bring back evidence of who sent the invitation.

Aim for 20–30 hours across the expansion. Measure first-time completion, time spent making decisions, repeated traversal and abandoned objectives before committing to a duration.

## Salvage, cargo and ships

A crash site teaches safe cutting. An abandoned lab rewards reconstruction, an escape pod rewards careful timing, orbital debris needs a tractor, and a forgotten hangar can offer a hull. Give wrecks stable identities and persistent recovered parts. Save removal and reward together. Keep mission items protected, preserve collected materials after recall, and migrate today's resource counts without imposing a retroactive cargo limit.

Start with suit equipment, ship cargo and station storage. Give technology sockets, artifacts and permanent blueprints their own views as they become useful. Refine salvage into repair components. Contracts create local demand and fund repairs or trade. Show capacity and the destination of a transfer before accepting it.

| Ship | Handling and job |
| --- | --- |
| Horizon | Balanced explorer with the current cabin and familiar handling |
| Falcon | Quick response and high lateral agility for intercepts |
| Atlas | Heavy freighter with long braking distances and a broad cargo deck |
| Nomad | Long survey range and directional scanners |
| Mantis | Salvage tug with a cutting rig and tractor beam |
| Eclipse | Experimental gate technology and unusual warp behaviour |

Give each ship a distinct silhouette, cockpit sightlines, engine sound and braking character. Model visible modules, retracting tools and gear, paint and cockpit instruments. Store one record per hull, plus the active hull and last safe berth.

## Visual and audio experiments

Profile a representative Android device in the same daylight, eclipse, orbit and crowded dock scenes. Compare frame-time percentiles, sustained heat, memory, draw calls, overdraw, shader compilation and installed size. Keep a low-cost path at each quality level. [Existing rendering constraints](RESEARCH.md)

* Bake occlusion into vertices on hard surfaces. Use local prefiltered cubemaps for hangars, analytic sky reflections outside, and mesh shafts where sunlight passes through windows.
* Test short, distance-faded parallax on rock faces with existing height data. Preserve the current anti-tiling material mapping. Use small geometry decals for cuts, blast marks, weathering and tracks.
* Share moving weather masks across surface roughness, cloud shade, wind and visibility. Test tree impostors beyond the instanced groves, quality-dependent mesh detail and reusable material palettes.
* Extend Earth with coastal vegetation and settlements, Mars with eroded fins and vortices, Europa with blue ice seams and geysers, Titan with methane rain and shoreline haze, Io with ash and lava flows, Saturn with navigable ring debris and shadows.
* Explore gloved hands, responsive instruments, canopy rain and dust, gear compression, entry vibration, cabin acoustics, muffled suit audio and occasional radio calls. Respect shake and volume settings. Add a photo mode with exposure control and a personal journey log.

## Beyond Sol

Prototype one authored landing and return route first. Use deterministic terrain and biome seeds for the spaces between handcrafted landmarks. Preserve stable world IDs, save positions and a safe route home. Budget optional assets separately while keeping the base journey offline.

Possible settings include a red twilight belt at Proxima, binary sunsets around Alpha Centauri, closely spaced worlds at TRAPPIST-1 and the fictional Eidolon system of the gate builders. Clearly distinguish imagined landscapes and settlements from the measured geography of Sol.
