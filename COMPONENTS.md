# Components

Source of truth: `src/shared/Shared/ComponentRegistry.luau`. Each entry has id, name, category, pins (breadboard
offsets or off-board pins), sim model, default props, editable option lists, price, tier, colour, description,
interfaces. Pinouts follow the real packages.

| Tier | Components |
|---|---|
| 0 | Plot devices: Lamp Post, Big Fan, Gate Opener (drive the lamp/fan/gate on the player's plot), Resistor (10 Ω–1 MΩ), Potentiometer, Ceramic capacitor, Diode 1N4148, LEDs (red/green/yellow/blue/white), Tactile button (straddles), Slide switch SPDT, 9 V battery, 2×AA pack |
| 1 | Fuse, Piezo buzzer |
| 2 | Electrolytic capacitor, Inductor, Signal transformer, Zener 5.1 V, RGB LED, NPN 2N3904, PNP 2N3906, N-MOSFET 2N7000, logic-level power MOSFET, P-MOSFET, 7805, 3.3 V LDO, LM358, LM393, 555, 5 V relay, LDR, NTC thermistor, TMP36-style sensor, DC motor |
| 3 | Hall sensor, PIR, ultrasonic ranger, IR distance, 6-axis IMU (I²C), environment sensor (I²C), micro servo, stepper + driver, 7-segment (CC), 16×2 LCD (I²C), 128×64 OLED (I²C), Volta Uno, Volta S3 |
| 4 | Volta Pi |
| 5 | 74HC00, 74HC02, 74HC04, 74HC08, 74HC32, 74HC86, 74HC74, 74HC161 |
| 6 | Volta FPGA-1 |

Logic-designer blocks (LogicGraph): INPUT, OUTPUT, CLOCK, CONST1, AND, OR, NOT, XOR, NAND, NOR, XNOR, BUF,
MUX2, DEMUX2, HALF/FULL_ADDER, ADDER4, DFF, TFF, REG4, COUNTER4, RAM16x4, DECODER2, HEX7, PACK4, SPLIT4, ALU8.

## Adding a component
1. Add an `add({...})` entry in the registry (pins, sim, props, tier, price, desc).
2. If it needs new physics, add `Builders.<sim>` in CircuitSolver (stamp / check / commit).
3. Optional: a mesh named after the id in `ReplicatedStorage.CircuitVerseAssets.Components`.
4. Add a solver test.
