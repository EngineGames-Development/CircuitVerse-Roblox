# Engineering tiers

Tiers unlock with rank (XP from missions, contracts, challenges and achievements). **Tiers gate rewards, not
access** (since 2026-11-29): every lab is open to walk into, and every mission can be tried and is verified on any
bench. Above the player's tier a passed mission shows "reward unlocks at Tier n" and pays nothing yet; submitting it
again after reaching the tier claims it. A tier still unlocks its components in the career shop and inventory
(sandbox and taster benches have every part). Every lab has a taster bench at the front (Content/Puzzles, `lab` field):
Soldering (First Joints), Analog (Transistor Switch, Night Light), Embedded (Blink!), Computer (Twice as Fast),
Digital (NAND Only), FPGA (Upside Down), PCB (Route It), Research (Night Watch).

| Tier | Rank needed | Lab | Stations | Missions (ids) | New engines |
|---|---|---|---|---|---|
| 0 Fundamentals | Hobbyist | Main Workshop | breadboard | t0_first_light, t0_ohms_law, t0_series, t0_parallel, t0_divider, t0_button, t0_switch | DC solver, multimeter, diagnostics |
| 1 Soldering & PCB assembly | Hobbyist | Soldering Lab | solder | t1_first_joint, t1_timer_board, t1_repair, t1_fused | SolderModel (server timing), board test |
| 2 Analog | Apprentice | Analog Lab | breadboard + scope/gen | t2_rc, t2_555, t2_transistor, t2_night_light, t2_regulator, t2_amp, t2_relay | transient, BJT/MOSFET, op-amp, 555, relay |
| 3 Embedded | Electronics Technician | Embedded Lab | embedded (Uno / S3) | t3_blink … t3_alarm (10) | CLite runtime, GPIO/ADC/PWM/I²C/servo/ultrasonic |
| 4 Computing | Embedded Developer | Computer Lab | pi | t4_pi_blink, t4_logger, t4_network | PyLite, VirtualFS, PiShell, network relay |
| 5 Digital & CPU | Hardware Engineer | Digital Lab | logic, cpu | t5_half_adder, t5_full_adder, t5_mux, t5_alu, t5_fib | LogicGraph, OHM-8 |
| 6 FPGA | Digital Engineer | FPGA Lab | fpga | t6_led, t6_counter, t6_divider, t6_fsm, t6_seven | VeriLite + board I/O + waveforms |
| 7 PCB | FPGA Engineer | PCB Lab | pcb, solder | t7_indicator_pcb, t7_sensor_pcb, t7_mcu_pcb | PcbModel DRC + fab, PCB → solder |
| 8 Advanced | Systems Engineer | Research Lab | all (sandbox) | t8_weather, t8_cpu_io, t8_fpga_datapath | combined systems |
