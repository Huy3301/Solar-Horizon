# Orbital field notes

Work starts from 1.2.4 at `93e7679` on `codex/orbital`. [Expansion roadmap](ROADMAP.md)

The starting build includes persistent expedition routes and field notes, hold-to-accelerate flight, free warp outside the atmosphere, lighter eucalyptus groves, lossless APK compaction and a cockpit with side windows. The flight camera holds the selected angle. The crosshair, H and right stick click ease it forward.

## Decisions to preserve

* Keep manual flight available, including after an aborted approach. Keep atmospheric pads and orbital berths distinct even though both belong to Earth.
* Keep the 43-step campaign and six field expeditions usable on existing saves. The optional station visit should survive leaving the app and award each rescue once.
* Keep the Android package ID and test signer for in-place updates. Ship asset sources alongside imported models. Run the touch suite, story bots and visual captures as well as gameplay tests.
