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

## Active
Visual QA and asset import (both blocked on user actions, see Blockers).

## Blockers
* Upload directory approval for `assets/blender/export` (MCP Permissions).
* Visual verification: Studio capture is blank; desktop screenshots were declined.
* Product/pass ids for monetization (owner decision).
* Name decision: Roblox page says "CircuitVerse: Electronics Lab"; the code and docs use OHMWORKS.

## MCP capabilities found
Roblox Studio MCP: execute_luau (Edit/Server/Client), multi_edit, playtest control, console, keyboard/mouse
input, open_cloud_invoke (assets granted, DataStores granted), insert_asset, generate_animation (unused yet),
screen_capture (returns blank here). Blender MCP add-on not connected, so Blender is driven via
`blender --background --python`. Rojo 7.7.1 syncs src/ → Studio.

## Testing
37/37 engine tests pass; single-player end-to-end loop verified (see TESTING.md).

## Technical debt
* Client UI redraws whole editors on change (fine at current sizes; optimise if circuits grow).
* PWM averaged in the solver; oscilloscope shows averaged levels.
* BenchVisual off-board wire anchors use the dev-board header part, not exact pins.
* No Selene/StyLua run locally yet (CI config added).

## Known bugs
None confirmed beyond TESTING.md's "not verified" list.
