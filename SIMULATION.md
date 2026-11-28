# Circuit simulation

`src/shared/Simulation/CircuitSolver.luau` is a nodal-analysis simulator built for real-time play.
**It is not SPICE.** It is good enough to make wrong circuits fail in the right way.

## Method

* Nets come from `CircuitModel.BuildNets`: union-find over breadboard strips (5-hole columns, four long
  rails) and wires. Ground (node 0) is the bench PSU negative terminal.
* Every element is stamped as conductance, current source or voltage-controlled current source. Voltage
  sources are Norton equivalents (small internal resistance), so the system stays purely nodal.
* `gmin` (1e-9 S) to ground on every node keeps floating islands solvable.
* Dense Gaussian elimination with partial pivoting.
* Non-linear devices use piecewise-linear regions; each time step iterates until every device's region is
  self-consistent (≤ 40 iterations, otherwise flagged "approximate").
* Capacitors and inductors use backward-Euler companion models; default step 5 ms (20 Hz × 10 substeps).

## Device models

| Device | Model |
|---|---|
| Resistor | conductance; burns open after 0.5 s above 4× power rating |
| Potentiometer | two resistors around the wiper |
| Capacitor | BE companion; polarised parts fail on reverse > 1.5 V or over-voltage |
| Inductor | BE companion with series resistance |
| Diode / LED | PWL: off (1 nS) / on (Vf + Rs); LEDs burn out above `burnCurrent`; brightness ∝ current |
| Zener | adds reverse breakdown region at Vz |
| RGB LED, 7-segment | several diodes on a shared cathode |
| NPN / PNP | BE diode + CE VCCS (Ic = β·Ib) with cutoff / active / saturation regions |
| MOSFET | off below Vth, otherwise conductance min(1/Ron, k·(Vgs−Vth)), damped fixed-point |
| Regulator | pass element: regulating / dropout / off |
| Op-amp (LM358) | Norton VCVS, gain 1e5, clamped to 0.02 V … VCC−1.5 V; no slew/bandwidth |
| Comparator (LM393) | open-collector output (needs pull-up) |
| 555 | SR latch on TRIG < Vcc/3, THR > 2Vcc/3, RESET; push-pull OUT, DIS sink. Astable RC works |
| 74HC logic | CMOS inputs (threshold Vcc/2), push-pull 50 Ω outputs, edge-triggered 74HC74/74HC161 |
| Relay | coil resistor; contacts switch with hysteresis between steps |
| Fuse | blows after 50 ms above rating |
| Loads (motor, buzzer) | resistor; motor "speed" ∝ voltage (no back-EMF) |
| Sensors | LDR (1 MΩ dark → 1 kΩ bright), NTC (β model), TMP36-style (0.5 V + 10 mV/°C), digital PIR/Hall, IR distance |
| Protocol devices | ultrasonic, I²C IMU/env/LCD/OLED, servo, stepper: supply load + data path through the HAL |
| Board pins | Norton 25 Ω drivers, 35 kΩ pull-ups, high-Z inputs; 5 V / 3V3 rails; over-40 mA warnings |
| PWM | modelled as its average voltage (documented simplification) |
| Bench PSU | constant-voltage with current limit (CV ↔ CC) |
| Function generator | square / sine / triangle, 50 Ω output |
| Transformer | ideal VCVS coupling (passes DC: simplification) |

## Instruments

* **Multimeter**: voltage = node difference; current = selected part's branch current; resistance/continuity =
  1 mA injected into a de-energised clone (like a real meter, measure with power off).
* **Oscilloscope**: two channels sampled every substep (400-sample ring buffer).
* **Diagnostics**: dangling leads, leads shorted by one strip, burnt/blown/bulged parts, LED overcurrent with the
  resistor it needs, reverse-biased LEDs, PSU in current limit, battery shorts, GPIO overcurrent, solver
  non-convergence.

## Known simplifications

No AC small-signal analysis, no device capacitances, PWL rather than exponential diodes, PWM averaged, op-amps
ideal-ish, transformer passes DC, motors without back-EMF, I²C/ultrasonic timing modelled at protocol level.
