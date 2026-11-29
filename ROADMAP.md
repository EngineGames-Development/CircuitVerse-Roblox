# Roadmap

| Version | Milestone | State |
|---|---|---|
| 0.1 | Core engines (registry, circuit model, solver, languages) | ✅ |
| 0.2 | Digital engine (VeriLite, logic graph, OHM-8) | ✅ |
| 0.3 | Bench runtime (HAL, BenchRunner, Pi shell/FS) | ✅ |
| 0.4 | Game layer (services, world, UI, missions, soldering, PCB) | ✅ built · partially playtested |
| 0.5 | Visual QA pass, Blender kit imported ✅, mentor NPC + animations, audio ✅, casual first-session layer (started) | ⏳ next |
| 0.6 | Multiplayer test pass (invites, visits, network relay), balance pass | ⏳ |
| 0.7 | Branding assets (icon, thumbnails from in-game captures), store page copy | ⏳ (copy drafted in docs/BRANDING.md) |
| 0.8 | More content: contracts, CPU builder missions on the logic canvas, research projects | ⏳ |
| 0.9 | Monetization activation (after ids), performance profiling, mobile UI pass | ⏳ |
| 1.0 | Public release | ⏳ |

## Casual layer (keep the real simulation, make the first session fun)
The simulation is the game's strength, but the first minutes asked for reading and theory, the exciting labs were
rank-gated, the UI assumed a mouse, and wins only showed on a screen. Plan, in order:
1. ✅ **Quick Start** (2026-11-29): beacon to the player's own bench, a guided first circuit (one step at a time,
   auto-selected tool/part, pulsing enlarged targets), celebration, server-verified first mission, a lamp lights
   up in the world, hand-off to the mission board.
2. ✅ (first cut, 2026-11-29) **Circuits that do things in the world**: Lamp Post, Big Fan and Gate Opener parts
   drive a lamp, fan and gate on the player's plot, simulated by the server so visitors see it. Still to come:
   robots, and the plot visibly growing with what they built.
3. ✅ (first cut, 2026-11-29) **Short puzzle rooms**: Puzzle Arcade with 11 tier-0 puzzles, 3-star rating (21 puzzles across arcade and labs). Still to
   come: more puzzles, puzzles for the other labs (feeds item 4).
4. ✅ (first cut, 2026-11-29) **Gate rewards, not access**: open labs, held mission rewards, taster puzzles in the
   Analog and Embedded labs. Tasters in every lab up to Tier 7 since 2026-11-29 (Research Lab has none).
5. ✅ (first cut, 2026-11-29) **All-platform pass**: touch, gamepad, VR and small screens (see CONTROLS.md).
   Needs checks on real phones, a console controller and a headset. Blocks-first coding for the embedded station added 2026-11-29 (Pi / Python blocks not yet).
6. **Measure**: publish a test build, watch day-1 retention and session length, observe a few target-age players.

## Next tasks (priority order)
1. Human visual QA in Studio; fix layout issues (and listen to the audio levels).
2. Casual layer items 2–6 above.
3. Publish the mentor talk animation (manual, see ASSET_CATALOG.md).
4. Multi-client collaboration test.
5. Thumbnails and icon from real in-game captures.
