# Changelog

## Unreleased
* **Daily challenge**: one puzzle per UTC day, the same on every server, stepping through all 22.
  * A 3-star solve that day pays ◆40 + 40 XP once, plus ◆10 per streak day (cap 7 days).
  * The streak ends after a missed day.
  * The picker shows a banner (puzzle, lab, time left, streak) and marks the row "★ TODAY". The result window shows
    the bonus.
  * A sign at the Puzzle Arcade shows today's puzzle.
  * New achievement Regular (7 dailies). The profile stores `daily = { day, streak }`.
* **Research Lab taster**: Night Watch. An Uno turns an LED on by itself in the dark from a light sensor on A0, and
  can be solved with the "if analog" block. Every lab now has a taster bench.
* **Puzzle stars count**:
  * The picker shows "★ earned / possible here".
  * A `puzzleStars` stat, and achievements Puzzler (1 puzzle), Puzzle Pro (10), Star Collector (30 ★) and
    Constellation (60 ★).
* Puzzle presets can set part values (Night Watch's 10 kΩ divider is bolted at that value).
* Rank and tier toasts say what a rank unlocks now (rewards and parts), not that a lab opens.
* **Pi blocks**: the Volta Pi has a Blocks tab too.
  * The same blocks generate PyLite (gpio, time, `while True:`), with Pi pins (GPIO 2–27), OUT / IN / PULL_UP and
    PWM as a percentage. Beep and analog blocks are Uno-only.
  * The program lives in `/home/volta/blocks.py`, and ▶ Upload & Run types `python blocks.py` in the terminal, so the
    Pi checks the program the same way as a typed one.
* **Block coding** (`Languages/Blocks`, `UI/BlocksEditor`): embedded benches have a Blocks tab.
  * Blocks: set pin mode, turn pin on/off, brightness, wait, beep, print, if pin, if analog, repeat.
  * Blocks go into "when the board starts" or "forever". Fields are tap / type, and blocks can be moved up / down or
    removed.
  * The blocks write real CLite into the Code tab, so upload and server checks are the same as for typed code. The
    block program is kept as a comment in the code, so it reopens as blocks.
  * Untrusted block data is cleaned: known types only, numbers clamped, no quotes in text, nesting ≤ 4, ≤ 80 blocks.
* **10 more puzzles (21 in all)**:
  * Arcade: Two-Key Lock (AND), Either Door (OR), Dimmer, Half Way (2.5 V divider), Slow Charge (RC time constant).
  * Embedded: Press to Light (read a button in code).
  * Digital: AND from NAND, Majority Vote.
  * FPGA: Swap Halves.
  * Soldering: Find the Faults (repair board).
  * New checks: `inputLogic` (each button on its own, so series and parallel wiring are told apart) and `dimmer`
    (the knob must really change the LED current).
* **Taster puzzles in every lab**:
  * Soldering: First Joints, rated by board quality.
  * Computer: Twice as Fast, Python on the Pi.
  * Digital: NAND Only, XOR from at most 4 NANDs for 3 stars.
  * FPGA: Upside Down, HDL.
  * PCB: Route It, one copper layer.
  * Each puzzle can load a circuit, code, Pi files, a logic graph, a solder board or a PCB. Puzzles are rated by
    pieces, gates, quality or simply solving. The logic rules keep the puzzle's I/O blocks and its gate supply.
    Reset reloads the puzzle on every station.
* Fix: Pi missions verify the program run from the terminal (`python …`); before, the Pi never sent it, so "GPIO from
  Python" could not pass.
* The FPGA editor, Pi files, logic designer and PCB editor follow server updates (puzzle loads, collaborators).
* **All platforms** (`Controllers/Platform`): mouse, touch, gamepad and VR.
  * Small screens: the breadboard fills the window, and the parts list and instruments are drawers. The board
    zooms (− / +, L1 / R1; 160% on touch) and has 18 px tap pads around each 9 px hole.
  * Touch: tap to preview, tap again to place.
  * Gamepad: windows auto-select their first button; B closes the top window; selecting a hole previews; Y rotates,
    X deletes; soldering is R2 to heat and X to feed.
  * Hold buttons (inspector, FPGA board) work with a finger or A.
  * Soldering has an on-screen Feed button, and only the press that started heating ends it.
  * Logic blocks drag by touch; the PCB editor has a Rotate button; the code gutter uses the tap position.
  * Windows never exceed the screen; the HUD bar, dock and toasts shrink on phones; hints use the player's input
    words.
* **Gate rewards, not access**: lab tier doors no longer block; early visitors get a short "you're early" note.
  Missions above the player's tier are verified but their reward is held until that tier (submit again to claim).
  Taster puzzle benches in the Analog lab (Transistor Switch, Night Light) and Embedded lab (Blink!).
* Code tab now follows code changes from the server (puzzle starter code, Reset, collaborators' edits).
* Fix: a parts shelf stood in the south doorway of the Workshop, Collaboration Hall, Embedded and Research labs.
* **Puzzle Arcade** on the entrance plaza: 4 benches and 6 short puzzles (Spark, Too Bright!, Doorbell, Series
  Pair, Two Lights, Pick a Colour). Each has a bolted-down preset, a small part supply and one goal; the server
  checks it with the mission checks and gives 1–3 stars for the pieces used (best kept; XP for each new star,
  coins on the first clear). Parts list shows only the puzzle's parts and how many are left; Hint, Reset, Next.
* **Plot devices**: every personal bench has a lamp post, a fan and a gate on its plot. New parts in the
  "Your Plot" palette group (Lamp Post, Big Fan, Gate Opener, tier 0) drive them; the server simulates plot circuits
  itself, so everyone on the server sees the same result. New missions *Light Up Your Plot* and *Doorbell Gate*.
* **Quick Start**: new players get a beacon to their own bench and a guided first circuit (pulsing, enlarged
  targets; tool and part picked for them), a celebration, the first mission verified by the server, a lamp in the
  world and a hand-off to the mission board. Skippable.
* Fix: an LED with an unconnected cathode counted as lit (and passed First Light); LEDs need ≥ 0.1 mA now.
* Fix: 3D LED glow with kit meshes (the effects loop died on a Model body); effects ticks are isolated.
* Audio: licensed Roblox / Pro Sound Effects / APM sounds for UI, circuit edits, soldering, Verify/Run, mission
  verdicts, ambience and music; per-sound volumes; the solder sizzle stops when the joint finishes; dock buttons click.
* Prompts: one `PromptTriggered` listener instead of per-prompt hooks (StreamingEnabled-safe); no double opens.
* Leaderboard display names are cached.
* Lint: Selene warning-free, tree formatted with StyLua 2.6.0 (`collapse_simple_statement = "ConditionalOnly"`); CI
  enforces both. Rokit pins selene 0.32.0 and StyLua 2.6.0.
* Logic designer: INPUT/OUTPUT/CLOCK blocks have an editable name (truth-table missions were not solvable in the UI
  before); clearer status after connecting.
* CPU console no longer lists the output port's reset value as program output.
* `pulseIn(pin, LOW)` on an ultrasonic echo times out to 0 instead of measuring the HIGH pulse; `level` defaults to HIGH.
* Studio-only `CVTestHook` for automated UI tests (not created in live servers).
* Blender kit imported into the place (16 assets): breadboard LEDs, electrolytics, buttons and DIP ICs use kit
  meshes; benches get stools, multimeter, PSU, solder station and iron. `KitColors` (generated by
  `tools/blender/kit_colors.py`) restores the colours Studio's importer drops. LED tint no longer recolours the legs.
* Rebrand: the game is **CircuitVerse: Electronics Lab** (was OHMWORKS in early builds). Rojo roots renamed to
  CircuitVerse / CircuitVerseServer / CircuitVerseClient / CircuitVerseBuilders / CircuitVerseTests; tags use the
  `CV` prefix; DataStores renamed to `CircuitVerse_*` (pre-release data reset).

## 0.4.0 (2026-11-28)
* Game layer: services, persistence, missions/contracts, shop, monetization scaffolding, social systems.
* World builder: 10 rooms, 44 workstations, tier doors.
* Client: HUD, breadboard editor + instruments, IDE + debugger, Pi terminal, FPGA tabs, CPU console,
  logic designer, PCB editor, soldering station, menus.
* Blender asset kit (15 models) and build script.

## 0.3.0
* Bench runtime: hardware API, BenchRunner, Volta Pi filesystem and shell.

## 0.2.0
* VeriLite HDL, logic graph, HDL library, OHM-8 CPU and assembler.

## 0.1.0
* Component registry, circuit model, nodal solver, CLite/PyLite interpreter.
