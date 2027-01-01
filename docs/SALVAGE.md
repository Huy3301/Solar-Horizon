# Salvage · The Silent Freighter

Development branch `codex/salvage` starts at Orbital `2c00dd0`. The [roadmap](ROADMAP.md) covers later missions. [Orbital](ORBITAL.md) records the station and prior Android build.

## First checkpoint

The saved mission state is ready for integration. No player interaction or new APK at this checkpoint. The 1.3.0 build remains playable.

* The freighter Meridian carries the traffic relay that AURORA needs. `GameState.meridian` stores one stage and the amount of cutting already done. An older save starts with an intact wreck.
* The sequence is briefing, registry identification, safe cutting, taking the relay and installing it at Flight Control. A partial cut survives releasing the trigger and reloading. The cutter refuses the pressurised side.
* The stage determines both the empty mount and the protected relay aboard Horizon. Workshop purchases cannot consume the part. Only a successful installation can trigger a reward.
* Godot 4.7.2 passed import and the salvage, saves and orbital groups (19, 38 and 32 checks respectively). For a focused run use `godot --headless --path . --script res://tests/run_tests.gd -- only=salvage`.

## Next playable pass

Give Vale a lead after Last light. Plot a distinct Mars wreck route while keeping Jezero accessible. Make the damaged registry legible on foot and give the player a physical pressure clue before cutting. Use existing mining controls for the vented hatch. Return to AURORA to restore a visible traffic display. Test wrong choices, repeated visits, save boundaries and departure from both berths. Keep the campaign and expedition selection intact.
