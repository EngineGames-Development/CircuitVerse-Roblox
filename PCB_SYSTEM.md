# PCB system

`Simulation/PcbModel.luau` (logic) + `client/UI/PcbEditor.luau` (editor) + `BenchService` ops (authority).

## Model

* Board: `w × h` cells on a 0.1" grid, 1 or 2 copper layers (`T`, `B`).
* Footprints: `axial radial2 led to92 to220 dip8 hdr2 hdr3 hdr4` (through-hole pads on both layers).
* Nets: name → `REF.pin` list (from a template schematic, or edited for custom boards).
* Traces: orthogonal or 45° segments on a layer; vias join layers.

## Checks (`Pcb.Analyze`)

* **Short**: copper islands that join two nets.
* **Clearance**: different nets in 4-adjacent cells on one layer.
* **Unrouted**: pins of a net in more than one island (ratsnest lines drawn in the editor).
* **Overlap**: two footprints sharing a pad cell. Unplaced parts are warnings.

## Manufacturing (`Pcb.Manufacture`)

Requires zero DRC errors and zero unrouted connections. Cost = base + area × material + layers + holes;
yield falls with routing density and layer count. Both are game estimates. Career benches pay coins and get a
`pcb:<template>` inventory item; the board can then be assembled at a soldering station ("From my manufactured
PCB"), where its pads become solder joints.

## Workflow

New project (template) → place parts (R rotates) → route (L-routes split automatically) → layer toggle / vias →
Run DRC → Manufacture → solder at a soldering station → test.

## Templates

`indicator` (J1, R1, D1), `sensor_breakout` (J1, R1, LDR1, C1), `mcu_board` (U1 DIP-8 MCU, U2 regulator, C1, C2,
R1, D1, J1 header).
