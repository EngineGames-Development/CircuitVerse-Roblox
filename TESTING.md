# Testing

## Automated (Studio, Edit mode)

`require(game.ServerStorage.CircuitVerseTests:Clone().TestRunner).RunAll()` → **58 passed, 0 failed** (2026-11-29).

| Suite | Covers |
|---|---|
| CircuitSolver.spec | divider, LED current, LED burn-out, reversed LED, RC τ, NPN switch, PSU current limit, 74HC08, ohmmeter, 555 astable |
| Languages.spec | CLite arithmetic/int division, loops/arrays/recursion/switch, delay timing, runtime error line, parse error, infinite-loop throttling, structs; PyLite basics (f-strings, dicts, try/except, //, **, chained compare), indentation errors |
| VeriLite.spec | counter + wrap, carry via concat, hierarchy/parameters/case, testbench with delays + $display, static errors, combinational loop detection, memory + synthesis estimate |
| Digital.spec | I/O block renaming (identifier rules, uniqueness, survives serialize), half-adder truth table from gates, graph counter via library, width-mismatch rejection, OHM-8 CPU running an assembled program |
| Missions.spec | reference solutions for t0 (light, Ohm's law, button), t1 soldering + cold-joint rejection, t3 blink (+ wrong-rate rejection), t5 half adder, OHM-8 countdown + Fibonacci, t6 LED/counter/divider/FSM/7-seg, t7 PCB route + DRC + fab, t8 datapath |
| AssetKit.spec | kit mapping (LED/IC/cap/button, resistor stays procedural), fit length, uniform scale, base on surface, Z-long templates turned onto the pin axis, model templates with lift |
| BenchRunner.spec | Uno blink drives an LED, analogRead through a pot, Pi PyLite GPIO, ultrasonic via pulseIn (HIGH measures, LOW times out to 0), I²C LCD, FPGA counter on LEDs, Pi shell |

The runner clones the source tree per run because Studio caches `require` in the command bar.

## Playtest (Studio Play, single player): verified

| Feature | Result |
|---|---|
| Server boot, 44 benches registered, all services start | ✅ no errors |
| Client boot, loading screen → HUD, profile sync | ✅ |
| DataStore profile load (persistent = true) | ✅ |
| Bench claim, ops (clear, wire ×4, place ×2) through `Bench.Op` | ✅ all accepted |
| Career inventory consumption (resistor 20 → 19) | ✅ |
| Server-side mission verification (`t0_first_light`) | ✅ passed, +50 XP / +30 coins |
| Achievement "First Circuit" (+25 coins) | ✅ |
| 3D bench rendering of components and Beam wires | ✅ (6 objects) |
| Workstation window construction (opened programmatically) | ✅ no errors |

## Asset kit pipeline (Edit mode, stand-in kit): verified 2026-11-28
Stand-in parts with odd axes and sizes installed through `KitInstaller.Install` (8 found, 8 reported missing);
`BenchVisual.Render` on a cloned bench used the kit LED (tinted, base on the board), kit DIP model with label,
procedural resistor; `DressBenches` dressed 44 benches, the solder bench got 3 kit props with the primitive iron
hidden; `Undress` restored it. The **real Blender meshes have not been imported**, so their look is unverified.
Found and fixed on the way: DIP bodies were sized from pin 1 to the last pin, which share a column, so every chip
was 0.5 studs long; they now span all pin columns (1.75 studs for a DIP-14), procedural and kit.

## Real Blender kit in the place (Edit mode): verified 2026-11-29
`circuitverse_kit.glb` imported with File → Import 3D (Studio names the result `Scene`; kept as
`ServerStorage.CircuitVerseKitImport`). `Install` found all 16 assets (63 MeshParts, all upright, glb metres = studs).
The importer dropped every glTF base colour (all parts grey); `KitColors` restores them: 63/63 painted, 0 grey left.
`DressBenches` dressed 44 benches with no overlaps: stool seat at floor, multimeter replaces the decorative meter box in
its slot (offset ≤ 0.02, screen faces the operator), PSU and solder station on the surface, kit iron keeps the
original 35° tilt with its tip where the old tip was. `BenchVisual.Render` with real meshes: DIP-14 1.73 × 0.71 across
the channel with label, LED 0.60 tall, electrolytic 0.49 tall, resistor procedural, all bases on the board.
Checked numerically only: the look has not been seen on screen (capture is blank here).

## Interactive UI pass (Studio Play, real mouse and keyboard): verified 2026-11-29
Driven with Studio MCP `user_mouse_input` / `user_keyboard_input` on the live client. Benches are opened through a
Studio-only `CVTestHook` (BindableFunction under `CircuitVerseUI`, calls the same `openBench` as the prompt; never
created outside Studio); everything after that is real clicks, drags and typing.

| Station | What was done | Result |
|---|---|---|
| Logic designer | palette adds ×7, drag blocks (stepped mouse moves), delete mode, wire 6 ports, toggle inputs, truth table, Export HDL, rename by typing, Submit | ✅ lamps follow XOR/AND for all inputs; truth table and HDL correct; rename survives server sync; submit reaches the server, which refuses Tier 5 for a Tier 0 profile (correct) |
| Pi terminal | `ls`, `cat blink.py`, `python blink.py` typed + Enter | ✅ output correct, program ran 10 s and printed `done` |
| CPU console | Verify, Upload & Run | ✅ assembles; countdown 5→0, HALTED after 66 cycles |
| FPGA | HDL tab Verify, Upload & Run, Board I/O, hold BTN0, Simulate, Waveform tab | ✅ synthesis report; LED counter runs; BTN0 holds 0, counts again on release; 80-unit waveform drawn |
| Soldering | pick LED practice board, place 3 parts, solder 6 pads (hold + F ×5), Inspect, Test | ✅ flow works; joint 1 good; joints 2–6 correctly failed as overheated because tool-call latency made the holds too long (harness limit, not a game bug); test report lists every failed joint |
| PCB | LED Indicator template, place J1/R1/D1, route 6 traces, Run DRC, Manufacture | ✅ 0 DRC errors, 0 unrouted; fabrication confirm dialog shown and cancelled (not fabricated, to keep the owner's profile coins) |
| Menus | missions, shop, projects, career, learn | ✅ all open with content (no purchases made) |

Bugs found and fixed by this pass: I/O blocks in the logic designer could not be renamed, so the truth-table
missions (half adder, full adder, mux) were impossible through the UI (now an editable name field + `Graph.SetLabel`);
the logic status line kept saying "click an input port" after a connection; the CPU console listed the output
port's reset value as a first `OUT ← 0`.

Not covered: completing Tier 1+ missions end to end (needs a progressed profile; only Tier 0 was completed, in the
earlier playtest), fabrication and shop purchases (would spend the owner's coins), the breadboard and embedded
benches' new paths (covered by the earlier playtest), and how any of it looks (screen capture is blank).

## Prompts, leaderboards, lint (2026-11-29)
* **ProximityPrompt with a real E key press** (Studio Play): bench (Workshop_1 → Breadboard Station window, bench
  claimed), terminal (Mission board → Missions & Contracts) and mentor NPC (dialogue) all open. Found and fixed: prompts
  were hooked once when their tagged model appeared, which breaks with StreamingEnabled (the prompt part can stream in
  later, or the model streams in again); now one `ProximityPromptService.PromptTriggered` listener resolves the owner
  from the prompt's ancestors, and a bench can't be opened twice at once.
* **XP leaderboard** (Studio Play, real `CircuitVerse_XP_v1` OrderedDataStore): written, read back sorted and shown
  on the lobby wall within 2 s. Ordering across several real players needs a published server. Names are cached now.
* **Lint**: Selene 0.32.0 → 0 errors, 0 warnings, 0 parse errors (was 285 warnings, none a real bug); StyLua 2.6.0 →
  clean after formatting the tree once. CI now fails on any Selene warning and on StyLua differences.
* After the formatting pass: 55/55 tests, all 8 workstation kinds and 5 menus open in a playtest, no game errors.

## Quick Start (Studio Play, real mouse/keyboard): verified 2026-11-29
Forced with the Studio-only test hook (`CVTestHook` "quickStart"), so the owner's profile kept its progress apart
from the first run. Beacon (outline, "START HERE" label, guide beam) on the player's plot bench; E opens it with the
coach card; all 7 steps followed with real clicks on the pulsing targets (power-on is skipped when the plot's PSU is
already on); the coach does not advance while the loop is open; on closing it: confetti, mission submitted and
verified by the server (first run: +50 XP / ◆30), lamp + sparks over the bench, 3D LED glows, beacon moves to the
mission board; "Next mission" closes the bench and opens Missions & Contracts, beacon gone. "Clear & start" path for
a non-empty board is built but was not exercised (the plot resets on server restart).

Bugs found by this pass and fixed:
* **Simulation**: an LED whose cathode went nowhere counted as lit (nA through gmin), so `t0_first_light` passed
  with an open loop. LEDs now need ≥ 0.1 mA to count as lit (`Config.Simulation.LedVisibleCurrent`); tests cover
  the open loop, a 10 kΩ dim LED and the mission rejecting an open loop. 58/58.
* **3D LED glow** never showed with the Blender kit LED: the effects loop set `Material` on a Model, errored and
  died for the session. It now glows the non-metal parts, and each tick is isolated in `pcall`.

## Plot devices (Studio Play): verified 2026-11-29
63/63 tests (new `PlotDevices.spec`: registry, both plot missions pass/fail, server evaluation drives lamp/fan/gate,
the bench circuit is never mutated). In a playtest, edits sent from the client through the real `Bench.Op` requests
on the player's plot: Lamp Post across the rails → `Lamp` 0.83 and the PointLight on; Big Fan → `FanSpeed` 0.83 and
the rotor turns on the client; Gate Opener behind a push button → closed, pressing lifts the panel 3.1 studs,
releasing closes it. Seen from the client, so it is replicated state; a second client was not tested. The look
(placement, sizes) has not been checked visually. Ops were sent by script, not by palette clicks.

## Puzzle Arcade (Studio Play): verified 2026-11-29
67/67 tests (new `Puzzles.spec`: every preset loads and starts unsolved, a reference solution earns 3 stars for
each of the 6 puzzles, star thresholds, Doorbell rejects a plain jumper, the bench rules). Playtest: walked to
Puzzle1, E opened it and the picker popped up; clicked *Too Bright!* → parts list showed only "Resistor ×1",
strip "Pieces 1"; clicked Check → "Not yet: LED burnt out (213 mA)". Through the real `Bench.Op` requests the server
refused removing the bolted LED, a part outside the puzzle, changing the supply and a second resistor; removing the
loose jumper and placing the resistor worked. Check → ★★★, 1 piece, +55 XP / ◆15 (on the tester's real profile).
Next puzzle → Doorbell loaded (button ×1, 3D bench rebuilt). Reset → back to the preset, 0 pieces. Board edits
were sent by script, not by clicking holes; the look of the arcade was not checked visually.

## Open labs and tasters (Studio Play): verified 2026-11-29
69/69 tests (Puzzles.spec: reference solutions for the 3 taster puzzles, Night Light rejects a 220 Ω base resistor,
tasters belong to their labs, Blink loads its starter code). Playtest at Tier 1: walked through the Tier 3
Embedded lab's south door (first attempt was blocked by a shelf in the doorway, now removed) and got the "You're
early" note; E on the taster bench opened the Embedded taster picker; Blink! loaded with its starter code in the
code tab; code changed (set on the TextBox from a script: the harness' keyboard text input didn't reach the box)
and Check → ★★★, 0.88 Hz. `Mission.Submit t3_blink` at Tier 1 → passed, reward held for Tier 3, nothing paid. The
Analog tasters are covered by tests only, not played. The look of the new benches wasn't checked visually.

## All-platform input (Studio Play, emulated): verified 2026-11-29
69/69 tests. The platform was forced through the Studio-only test hook (`platform` action); the desktop viewport
was 1441 × 841. Clicks and keys went through the MCP input tools.
* **Touch + compact:** the parts list and instruments were hidden and the drawer buttons shown; board at 160%, hole
  pads 28.8 px.
  * ☰ Parts opened the drawer; picking Resistor closed it; hint "Tap a hole to place Resistor · ⟳ rotates".
  * The first tap on a hole previewed without placing ("tap again to place"; the server board was unchanged); the
    second tap placed it.
  * Found and fixed: the emulated pointer's hover counted as a preview, so the first tap placed. The preview now
    follows taps only (touch screens can also fire hover on a tap).
* **Gamepad:**
  * Opening the puzzle picker selected its first puzzle; B closed it.
  * Focus first went back to the bench window's Release button, now content first.
  * With the Select tool and a part selected, Y rotated it (server rot 1 → 2).
* **Not tested:**
  * Real phones, tablets, consoles and VR headsets.
  * Studio's device emulator (not reachable from the tools).
  * Hold-to-press with a finger or A; soldering with R2 / two fingers; logic touch-drag; the HUD shrink on a real
    small screen.

## Tasters in every lab (Studio Play): verified 2026-11-29
71/71 tests. Each of the 11 puzzles starts unsolved, and a reference solution earns 3 stars: the soldered board
scored 94% quality; the Pi blinked at 2 Hz; the XOR used 4 NANDs; the HDL inverts the switches; the PCB is routed
on one layer. Tests also cover that the NAND puzzle refuses XOR blocks, a seventh NAND, removing its output and
starting another solder board.

Playtest:
* **Computer taster:** the picker offered Twice as Fast, and the Files tab showed the puzzle's own `blink.py`. I set
  the file's text from a script, then typed `python blink.py` in the terminal (Enter pressed with the keyboard tool).
  Check → ★★★ at 1.88 Hz.
* **Digital taster:** the editor showed the a / b / y blocks. The palette refused XOR, and 2 NANDs reached the server
  with "Gates 2" on the strip (found and fixed: the counter stayed at 0 because the owner's own graph edits are
  quiet).
* **FPGA, PCB and Soldering tasters:** each loaded its starter HDL, the indicator PCB and the LED practice board, with
  "Quality 0% ★★★ ≥90".

Not played to the end in the UI: soldering, PCB routing, FPGA, and the NAND build (all covered by tests).

## Puzzle set 2 (Studio Play): verified 2026-11-29
73/73 tests:
* All 21 puzzles start unsolved and have a 3-star reference solution.
* Two-Key Lock rejects parallel buttons and Either Door rejects series buttons.
* Dimmer rejects a knob that isn't in the LED's path.

Playtest of Two-Key Lock:
* The picker listed 11 Arcade puzzles; row 7 was below the fold, so I scrolled the list with the mouse wheel and
  clicked it.
* Parallel buttons → Check: "Not yet: with 1 of 2 button pressed, the light is on".
* Reset → back to the preset (2 parts, 3 wires).
* Series buttons → Check: ★★★, 5 pieces, all 4 combinations.
* Parts and wires were sent through `Bench.Op` by script; Check, Reset and closing the result window were real
  clicks.

The other 9 new puzzles are covered by tests only.

## Block coding (Studio Play): verified 2026-11-29
78/78 tests (new `Blocks.spec`):
* Every block type compiles with the real CLite parser.
* Blink blocks solve Blink!; if-pin blocks solve Press to Light.
* The stored blocks round-trip, and hand-edited code is no longer treated as blocks.
* Hostile block data is cleaned.

Playtest on the Embedded taster, all with real clicks:
* Blink! loaded, and the Blocks tab showed the "typed as code" notice for the starter.
* Picked the setup target, added "set pin 13 as OUTPUT", then in the loop: on, wait 500, on, wait 500. Clicked the
  second "HIGH" to make it LOW.
* The Code tab showed the generated CLite.
* ▶ Upload & Run, then Check → ★★★ at 0.88 Hz.
* Closing and reopening the bench restored all 5 blocks.

Not tested: number fields typed by keyboard (the harness' text input doesn't reach text boxes), touch, gamepad.

## Pi blocks (Studio Play): verified 2026-11-29
80/80 tests:
* Every Pi block parses as PyLite, including an empty container (`pass`).
* Pi blink blocks at 250 ms solve Twice as Fast; the blocks read back.
* Pins are clamped to GPIO 2–27, and Uno-only blocks are dropped on the Pi.

Playtest on the Computer taster:
* The palette showed only Pi blocks with Pi defaults.
* Built the blink with real clicks: setup target, set pin 17 as OUT, on / wait / on (flipped to LOW) / wait.
* The waits were set to 250 by putting the text in the box and releasing focus from a script, which fires the
  same handler as typing; the harness' keyboard text doesn't reach text boxes.
* ▶ Upload & Run typed `python blocks.py` in the terminal, and the server stored the program.
* Check → ★★★ at 1.88 Hz. Reopening the bench restored the 5 blocks from blocks.py.

## Research taster, stars, achievements (Studio Play): verified 2026-11-29
81/81 tests (Night Watch has a typed reference solution and a block solution; its starter fails).

Playtest at the Research Lab taster:
* The picker showed "★ 0 / 3 stars here".
* Built Night Watch from blocks with real clicks: set pin 13 as OUTPUT; if analog A0 is above 512 → turn 13 HIGH,
  otherwise → turn 13 LOW (flipped by a click).
* ▶ Upload & Run, then Check → ★★★, +55 XP / ◆15.
* The toasts showed the "Puzzler" achievement and a rank promotion: this tester's real profile reached Apprentice
  from today's test solves.

Found and fixed:
* The preset divider resistor was at the default 220 Ω, so the first test run failed.
* The tier toast still said the lab "is open to you".

## Daily challenge (Studio Play): verified 2026-11-29
83/83 tests:
* The daily pick is deterministic, every puzzle comes up once per cycle, and consecutive days differ.
* The bonus pays once a day, streaks grow and lapse after a missed day, and the bonus caps at 7 days.

Playtest:
* `Puzzle.Daily` returned Doorbell (Puzzle Arcade, 7 h left), and the arcade sign read "Doorbell · Puzzle Arcade ·
  ★★★ for the bonus".
* The picker banner and the "★ TODAY" row showed.
* Solved Doorbell with 2 pieces (parts sent by script, Check clicked) → "Daily challenge done! +40 XP · ◆ +40 ·
  streak 1".
* A second submit the same day paid no daily bonus.
* Streaks across real days aren't played (covered by the unit test).

## Not yet verified / known issues

* **Visual QA**: Studio `screen_capture` returns blank frames in this environment, and desktop screen access was
  declined, so layout, colours and the look of the world have **not been visually checked**. Needs a human pass.
* Multiplayer (2+ clients): collaboration invites, visiting, network relay: untested (needs a multi-client test).
* Monetization: no real product/pass ids configured, so prompts are disabled by design; ProcessReceipt untested.
* Leaderboards: verified in Studio against the real OrderedDataStore with one player; multi-player ordering untested.
* Audio: all 16 ids load and the loops play (2026-11-29); levels and fit not checked by ear.
* Lighting.Technology must be set to Future manually: even the Studio MCP lacks the capability (re-checked 2026-11-29).
* Playtests log `rbxassetid://203785492 ... Asset type does not match`. That id is not referenced anywhere in the
  place or source (searched), so it comes from Studio/CorePackages content, not from this game.
* Rename check (2026-11-28): after the CircuitVerse rebrand, 47/47 tests pass and a playtest boots server
  (44 benches, `CircuitVerseRemotes`) and client (`CircuitVerseUI`, top bar, dock) with no game errors.

## Required external configuration
See MONETIZATION.md (ids), ASSET_CATALOG.md (asset upload, audio), README Setup (Rojo, Lighting).
