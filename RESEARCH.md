# Research log

Accessed 2026-11-28. Sources were read for design patterns and technical accuracy. No assets, code, branding,
maps or UI were copied from any of them.

## Roblox references

| Source | Findings | Design implication |
|---|---|---|
| Roblox logic-gate experiences ("Logics", "Circuit Creator 2" and similar sandboxes), via search results and listings | Popular builds are logic gates and wires on a grid; some add anti-cycle protection; players build calculators and mini-games | Digital sandboxes exist, but **analog electronics, soldering, microcontrollers and FPGA are missing**. That gap is the hook. We detect combinational loops instead of forbidding cycles, and support sequential logic properly |
| DevForum "Electronics [ALPHA] in roblox" (devforum.roblox.com/t/electronics-alpha-in-roblox/3173869) | A student project wanting a simpler TinkerCAD alternative | Validates demand for an approachable circuit sandbox; we keep the breadboard model close to real hardware |
| DevForum "I added circuitry simulation to my game" (devforum.roblox.com/t/i-added-circuitry-simulation-to-my-game/2474329) | Wires + gates + lamps let players build nearly anything | Emergent building is the long-term retention loop; we add structured missions on top |
| DevForum ProcessReceipt threads (devforum.roblox.com/t/best-way-to-use-processreceipt/282882, …/268980, …/4910527) | Receipts can fire again; record PurchaseId; return NotProcessedYet when the player isn't ready; Roblox may flag incorrect handlers | Receipt ids are persisted atomically with the grant inside the profile `UpdateAsync` |
| Roblox Creator docs: developer products (create.roblox.com/docs/production/monetization/developer-products) | ProcessReceipt contract | MonetizationService follows it; ids stay 0 until configured |

## Electronics references

| Source | Findings | Design implication |
|---|---|---|
| Swarthmore MNA notes (cheever.domains.swarthmore.edu/Ref/mna/MNA2.html) | MNA adds branch unknowns for voltage sources | We use Norton sources instead so the system stays nodal and small |
| QUCS technical docs (qucs.sourceforge.net/tech/node16.html) and eCircuit Center non-linear analysis | Diodes linearised per iteration with companion models; convergence by checking successive solutions | PWL device regions iterated to self-consistency each step |
| SpiceSharp MNA article (spicesharp.github.io) | Stamp patterns for conductance, current and controlled sources | `Ctx:G / Ctx:I / Ctx:VCCS` helpers |
| Arduino language reference (docs.arduino.cc/language-reference) | Functions / values / structure split; digital and analog I/O APIs; analogWrite 0–255 | CLite API mirrors names and ranges; Uno ADC modelled as 10-bit (general knowledge; S3 12-bit) |
| CircuitVerse.org (github.com/CircuitVerse/CircuitVerse wiki) | Established open-source digital logic simulator with that name | Kept the name **CircuitVerse** (owner decision) but always with the subtitle "Electronics Lab" and an original logo, palette and UI, so the two are not confused |
| Datasheet-level knowledge: 555, 74HC00/02/04/08/32/74/86/161, LM358, LM393, 7805, TMP36-class, HC-SR04-class, 2N3904/3906, 2N7000 | Pinouts, thresholds, typical behaviour | Registry pinouts follow the real packages so skills transfer to real benches |

## Ideas adapted
Grid snapping and strip highlighting (common in breadboard tools), truth-table generation, testbench-driven HDL
missions, DRC-then-fab PCB workflow (KiCad-style concepts), Arduino `setup()/loop()` structure.

## Deliberately not copied
Any game's UI layout, art, names, sounds, maps or code; Arduino/Raspberry Pi/Xilinx/Intel branding (boards are
"Volta Uno / S3 / Pi / FPGA-1"); real Linux (the Pi shell is a labelled simulation); real toolchains (synthesis
numbers are labelled estimates).
