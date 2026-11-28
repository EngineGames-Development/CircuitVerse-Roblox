# Architecture

## Principles

* **Shared engines, thin services.** Every simulation and language engine is a pure Luau module in
  `src/shared` that runs identically on server and client. Clients use them for live interaction; the server
  uses the same code for authoritative verification.
* **Server-authoritative state.** Currency, inventory, progression, bench contents, permissions, purchases and
  soldering timing live on the server. Clients send *intents* (ops); the server validates them with the shared
  models and replicates the result.
* **Data-driven content.** Components, missions, contracts, achievements, shop items, templates and tiers are
  tables. Adding a component is one registry entry (plus a solder model if it needs new physics).
* **One wire protocol.** `Net` exposes a single `RemoteFunction` (`Request`), a `RemoteEvent` (`Push`) and an
  `UnreliableRemoteEvent` (`Stream`). Actions are registered by name with a token-bucket rate limit; payloads are
  validated with `Net/Check`.

## Runtime map

```
ReplicatedStorage.CircuitVerse (src/shared)
  Shared/      Config, ComponentRegistry, Log, Signal
  Simulation/  CircuitModel, CircuitSolver, BenchRunner, HardwareAPI, LogicGraph,
               SolderModel, PcbModel, VirtualFS, PiShell
  Languages/   Lexer, CLiteParser, PyLiteParser, Runtime, VeriLite, HdlLibrary, Ohm8Assembler
  Content/     Missions, MissionChecks, Achievements, ShopCatalog, MonetizationConfig, CodeTemplates
  Net/         Net, Check
ServerScriptService.CircuitVerseServer (src/server)
  Main (bootstrap) → Services/
    DataService, ProgressionService, BenchService (+BenchVisual), MissionService,
    ProjectService, ShopService, MonetizationService, SocialService
StarterPlayerScripts.CircuitVerseClient (src/client)
  Main → Controllers/ State, HUD, BenchClient, Interact, Audio
         UI/ Kit, Workstation, CircuitEditor, CodeIDE, LogicEditor, PcbEditor, SolderStation, Menus
ServerStorage.CircuitVerseBuilders (src/builders)  World, Benches, BuildUtil   (Edit-mode only)
ServerStorage.CircuitVerseTests    (src/tests)     TestRunner + *.spec
Workspace  Environment, Labs, Workstations (tagged CVBench), InteractiveObjects, NPCs
```

## Service lifecycle

`Main.server` requires services in dependency order, calls `Init(services)` on each, starts `Net`, then calls
`Start()`. Services talk to each other through the `services` table and `Signal` events
(`DataService.ProfileLoaded`), not through globals.

## Bench data flow

```
player edits ──op──▶ Net.Request("Bench.Op") ──▶ BenchService
                                     │ role check (owner/collab) · rate limit · Check.* validation
                                     │ CircuitModel / LogicGraph / PcbModel / SolderModel / VirtualFS
                                     ▼
                     bench state updated ──Push "bench"──▶ every viewer (delta: circuit/code/graph/pcb/solder)
                                     └──▶ BenchVisual renders 3D parts + Beam wires on the physical bench
client BenchClient: Deserialize → BenchRunner.SetCircuit → local 20 Hz simulation → UI + 3D glow
submit ──▶ MissionService ──▶ MissionChecks.Run(server copy of bench) ──▶ Progression.Award (once)
```

## Persistence

* `CircuitVerse_Profiles_v1/u_<userId>`: profile with session lock `{job, t}`, schema `v`, migrations, sanitisation on
  load, autosave every 120 s, save on leave, save-all on `BindToClose`.
* `CircuitVerse_Projects_v1/p_<userId>_<slot>`: project blobs (JSON ≤ 60 KB), structured data only.
* `CircuitVerse_Shared_v1/<code>`: shared projects (name filtered with `TextService`).
* Ordered stores for XP and weekly challenge leaderboards.
* Developer-product receipts: PurchaseIds are stored **inside the profile** in the same `UpdateAsync` that
  saves the grant, so grants are idempotent.

## Security model

* Every remote action is rate-limited and type/size validated; unknown actions are rejected.
* Clients cannot set currency, inventory, XP, mission completion, `manufactured` PCBs or solder timing.
* User programs never become Luau: CLite/PyLite/VeriLite are parsed and interpreted with step budgets, call
  depth, heap and string limits; they reach the world only through the HAL tables supplied by `BenchRunner`.
* Text that other players can see (shared project names, network messages) passes `TextService` filtering.
* Bench edits require owner/collaborator role; visiting is read-only.

## Performance

* Circuit solver: dense Gaussian elimination, ~10–60 nodes typical, 10 substeps × 20 Hz on the client only
  while a bench is open. Non-linear iteration is bounded (`MaxNonlinearIterations`).
* Server simulates only on mission submit, bounded by check windows (≤ 12 s virtual).
* 3D: one Beam per wire, a few parts per component, PointLights only on lit LEDs of the open bench.
* World: ~2,000 parts, one SurfaceLight per ceiling strip.
