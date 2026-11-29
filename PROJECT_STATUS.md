# Project status · 2026-11-28

**Phase:** 0.4 → 0.5 (game layer built; QA, assets and polish next).

## Completed systems
Component registry (60+ parts, 9 tiers) · CircuitModel · CircuitSolver (DC + transient, non-linear devices,
failures, diagnostics, ohmmeter) · CLite/PyLite parsers + sandboxed runtime + debugger · HardwareAPI · BenchRunner ·
VirtualFS + PiShell · VeriLite HDL (parse, elaborate, simulate, synthesis estimate, netlist, waveforms) ·
LogicGraph → HDL · HDL library + OHM-8 CPU + assembler · SolderModel · PcbModel · 47 missions + 5 contract
templates + achievements + shop + monetization config · Net layer · 8 server services · world builder (10 rooms,
44 workstations) · client UI (HUD, breadboard editor + instruments, IDE, Pi terminal, FPGA tabs, CPU console,
logic editor, PCB editor, soldering station, menus) · Blender asset kit (15 assets) · docs.

## Repository
GitHub: `EngineGames-Development/CircuitVerse-Roblox` (private), branch `main`. Labels, milestones v0.5 / v0.6 / v1.0
and issues #1–#12 track the open work below. CI runs JSON validation, a docs check, `rojo build` and Selene
(fails on lint errors; warnings are reported). CI does not and cannot test gameplay in Roblox.

## Active
Casual first-session layer (ROADMAP.md › Casual layer): Quick Start done; plot devices (lamp, fan, gate) done; Puzzle Arcade (6 puzzles) done; open labs + held rewards + Analog/Embedded tasters done; all-platform input pass done (needs device checks); measurement next.
Visual QA (blocked on user action, see Blockers). The Blender kit is imported and installed (2026-11-29).

## Blockers
* Asset uploads through the MCP are still refused for `assets/blender/export` even after approval; the kit went in
  via File → Import 3D instead, so it reaches Roblox when the place is published.
* Visual verification: Studio capture is blank; desktop screenshots were declined.
* Product/pass ids for monetization (owner decision).

## MCP capabilities found
Roblox Studio MCP: execute_luau (Edit/Server/Client), multi_edit, playtest control, console, keyboard/mouse
input, open_cloud_invoke (assets granted, DataStores granted), insert_asset, generate_animation (unused yet),
screen_capture (returns blank here). The Blender kit is built headless via
`blender --background --python`. Rojo 7.7.1 syncs src/ → Studio.

## Testing
58/58 tests pass; single-player end-to-end loop verified; every station UI exercised with real mouse/keyboard input (see TESTING.md).

## Technical debt
* Client UI redraws whole editors on change (fine at current sizes; optimise if circuits grow).
* PWM averaged in the solver; oscilloscope shows averaged levels.
* BenchVisual off-board wire anchors use the dev-board header part, not exact pins.

## Known bugs
None confirmed beyond TESTING.md's "not verified" list.
