# FPGA system and VeriLite HDL

`Languages/VeriLite.luau` is a restricted Verilog-inspired HDL with parser, elaborator and simulator. It is
also the engine behind the logic designer and the OHM-8 CPU.

## Supported subset

`module … endmodule` (ANSI or classic ports), `input/output [msb:lsb]`, `wire`, `reg`, `integer`,
`parameter/localparam`, memories `reg [7:0] mem [0:15]`, `assign`, `always @(posedge/negedge …)`,
`always @(*)`, `always #N`, `initial` testbenches with `#delay`, `$display` (`%d %b %h %t %c`), `$finish`,
`begin/end`, `if/else`, `case/endcase`, `for`, blocking and non-blocking assignment, bit/part selects,
concatenation, replication, sized literals, every unary/binary/reduction/logical operator, `?:`, module
instances with named or positional ports and `#(.P(v))` overrides (flattened at elaboration).

**Not supported:** signed arithmetic, x/z (read as 0), > 32-bit signals, tasks/functions, `generate`,
SystemVerilog. The simulator states this in the IDE docs.

## Semantics

* Width rules: context-determined for arithmetic (so `{c, s} = a + b` keeps the carry), self-determined for
  concatenation, comparisons yield 1 bit.
* Each step: combinational fixed point over `assign` and `always @*` (combinational loops are detected), then
  edge detection on sensitivity lists, NB writes applied after all triggered blocks, repeated for cascaded clocks.
* Static checks: undeclared names, `reg` driven by `assign`, `wire` assigned in `always`, multiple drivers,
  undriven outputs (warning).

## Workflow in game

1. Open an FPGA workstation (Volta FPGA-1 is bolted to the bench).
2. HDL tab: write `module top`, press **Verify** (parse + elaborate).
3. **Simulated synthesis** report: LUT estimate, flip-flops, memory bits, muxes, logic depth, fmax estimate, RTL
   netlist. These are game estimates, labelled as such.
4. **Simulate**: runs a testbench (port-less module) or 40 board-clock cycles; the **Waveform** tab plots
   watched signals.
5. **Upload & Run**: the design runs on the board; **Board I/O** tab has 8 switches, 4 buttons, 8 LEDs,
   7-segment digit and a slowed clock (1 Hz … 1 kHz).
6. Missions verify with server-side test vectors.

## Board port conventions (top module)

| Port | Direction | Meaning |
|---|---|---|
| `clk` | in | board clock |
| `sw[7:0]`, `btn[3:0]` | in | switches, push buttons |
| `led[7:0]`, `seg[6:0]` (`{g..a}`), `an[3:0]` | out | LEDs, 7-segment |
| `io_in[15:0]` / `io_out[15:0]` / `io_oe[15:0]` | in / out / out | header pins into the breadboard circuit |

## Standard library (`HdlLibrary`)

`ohm_mux2 ohm_dff ohm_reg ohm_counter ohm_adder ohm_decoder2 ohm_ram ohm_clkdiv ohm_debounce ohm_hex7 ohm8_alu
ohm8_pc ohm8_cpu`: included automatically when referenced.
