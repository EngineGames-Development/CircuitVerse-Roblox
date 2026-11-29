<div align="center">

# Circuit**Verse** · Electronics Lab

**A Roblox electronics-engineering sandbox where the circuits are really simulated.**
Breadboards · soldering · Arduino-style programming · a Pi-style computer · digital logic · a CPU you can program · FPGA HDL · PCB design.

`v0.4.0` · pre-release · Roblox Studio + Rojo 7.7

</div>

> **Name note.** *CircuitVerse: Electronics Lab* is an original Roblox game and is not affiliated with the
> open-source logic simulator at circuitverse.org. We always ship with the "Electronics Lab" subtitle and our own
> look (see [docs/BRANDING.md](docs/BRANDING.md)). The name lives in `src/shared/Shared/Config.luau → Config.GameName`.

## What it is

CircuitVerse is a multiplayer engineering lab. You walk a facility of ten rooms, sit at real workstations and build
things that behave like electronics, because underneath each bench is a working simulator:

| Station | What you do | Engine underneath |
|---|---|---|
| Breadboard bench | Place parts, wire them, measure with the multimeter, watch the scope | Nodal-analysis circuit solver (DC + transient) |
| Embedded station | Write CLite (Arduino-style C), upload, debug, read the serial monitor | Sandboxed interpreter + GPIO/ADC/PWM/I²C hardware model |
| Volta Pi terminal | Use a simulated Linux-style shell, edit files, run PyLite programs | Virtual filesystem, command registry, Python-style interpreter |
| Logic designer | Drag gates and blocks, connect them, see truth tables | Graph → VeriLite compiler → HDL simulator |
| CPU console | Assemble OHM-8 programs and run them on a real RTL CPU | OHM-8 assembler + VeriLite RTL CPU |
| FPGA workstation | Write VeriLite HDL, synthesize, simulate waveforms, run on the board | VeriLite parser/elaborator/event simulator |
| PCB terminal | Place footprints, route two layers, pass DRC, manufacture | Grid PCB model with DRC and fab model |
| Soldering station | Place parts, solder joints, inspect, rework, test | Server-timed joint-quality model |

Missions and procedurally generated contracts are **verified by simulating your work on the server**, so any
working design passes and there are no stored answers.

## Engineering tiers

| Tier | Lab | New capability |
|---|---|---|
| 0 | Main Workshop | breadboards, resistors, LEDs, switches, PSU, multimeter |
| 1 | Soldering Lab | through-hole assembly, joint quality, inspection, repair, board test |
| 2 | Analog Lab | capacitors, inductors, transistors, MOSFETs, op-amps, 555, regulators, relays, scope, function generator |
| 3 | Embedded Lab | Volta Uno / S3 boards, CLite IDE, sensors, displays, motors, servos |
| 4 | Computer Lab | Volta Pi, shell, virtual FS, PyLite, networking |
| 5 | Digital & CPU Lab | logic designer, flip-flops, counters, memory, OHM-8 CPU |
| 6 | FPGA Lab | VeriLite HDL, synthesis estimates, waveforms, board I/O |
| 7 | PCB Lab | schematic nets, layout, routing, DRC, manufacturing |
| 8 | Research Lab | sandbox combining every system |

Sandbox benches (Workshop, Collaboration Hall, Research Lab) ignore tiers and inventory, so you can experiment freely.

## Controls

See [CONTROLS.md](CONTROLS.md). In short: **E** opens a workstation, **R** rotates, **W** wire tool, **Q/Esc** select,
**X/Del** delete, **F/Space** feeds solder while the iron is held.

## Repository layout

```
default.project.json   Rojo project (source of truth → Studio)
src/shared/            ReplicatedStorage.CircuitVerse  (engines, content, net, config)
src/server/            ServerScriptService.CircuitVerseServer  (services)
src/client/            StarterPlayerScripts.CircuitVerseClient (controllers, UI)
src/builders/          ServerStorage.CircuitVerseBuilders  (Edit-mode world generator)
src/tests/             ServerStorage.CircuitVerseTests  (Studio unit tests)
tools/blender/         Blender asset build script (reproducible 3D kit)
assets/                Blender source + exports, textures, icons, thumbnails
docs/                  design and system docs
```

## Setup

1. Install Rojo 7.7 (`tools/bin/rojo.exe` locally, or `aftman`/`rokit`) and the Rojo Studio plugin (`rojo plugin install`).
2. `rojo serve default.project.json`, then in Studio: **Plugins → Rojo → Connect**.
3. Build the world once (Studio command bar or Studio MCP):
   `require(game.ServerStorage.CircuitVerseBuilders:Clone().World).Build()`
4. Set **Lighting.Technology = Future** in Properties (scripts are not allowed to set it).
5. Run tests: `require(game.ServerStorage.CircuitVerseTests:Clone().TestRunner).RunAll()`
6. Press Play.

Rebuild the 3D kit: `blender --background --python tools/blender/build_assets.py` (see [ASSET_CATALOG.md](ASSET_CATALOG.md)).

## Status

Working end to end in Studio playtests: boot, profiles (DataStore), bench claim, validated edit ops, local
simulation, server mission verification, rewards and achievements, 3D bench rendering. 58 automated tests
pass. See [PROJECT_STATUS.md](PROJECT_STATUS.md) and [TESTING.md](TESTING.md) for what is and isn't verified yet.
There are no screenshots in this README yet because Studio's capture returned blank frames; see TESTING.md.

## Documentation

[ARCHITECTURE](ARCHITECTURE.md) · [SIMULATION](SIMULATION.md) · [PROGRAMMING_LANGUAGE](PROGRAMMING_LANGUAGE.md) ·
[FPGA_SYSTEM](FPGA_SYSTEM.md) · [PCB_SYSTEM](PCB_SYSTEM.md) · [COMPONENTS](COMPONENTS.md) · [MONETIZATION](MONETIZATION.md) ·
[ASSET_CATALOG](ASSET_CATALOG.md) · [RESEARCH](RESEARCH.md) · [ROADMAP](ROADMAP.md) · [TESTING](TESTING.md) ·
[docs/systems/TIERS](docs/systems/TIERS.md) · [docs/BRANDING](docs/BRANDING.md)

## License

All rights reserved by the project owner until a license is chosen (see [LICENSE](LICENSE)).
