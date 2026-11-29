-- CircuitVerse mission catalogue. Each mission names its workstation, rewards and the simulation
-- checks (Content/MissionChecks) that verify ANY working solution. Missions guide players through
-- the nine engineering tiers; nothing here restricts what can be built in sandbox mode.
local Missions = {}

local list = {}
local function m(def)
	def.xp = def.xp or 60
	def.coins = def.coins or 40
	def.skill = def.skill or "circuits"
	table.insert(list, def)
	return def
end

----------------------------------------------------------------- Tier 0 — Engineering Fundamentals
m({
	id = "t0_first_light",
	tier = 0,
	title = "First Light",
	station = "breadboard",
	xp = 50,
	coins = 30,
	brief = "Light an LED from the bench power supply. Every LED needs a series resistor to limit current.",
	steps = {
		"Wire the PSU + terminal to the top + rail and PSU − to the top − rail.",
		"Place a 220 Ω resistor from the + rail column into the board.",
		"Add a red LED: anode (long leg) to the resistor, cathode toward ground.",
		"Close the loop to the − rail. Press Run.",
	},
	hints = { "Holes in the same short column (a–e) are connected.", "If nothing lights, flip the LED: current only flows anode → cathode." },
	checks = { { type = "ledLit", min = 1 }, { type = "noFailures" } },
})
-- Plot missions: the circuit drives something in the world next to the player's personal workshop bench.
m({
	id = "t0_plot_lamp",
	tier = 0,
	title = "Light Up Your Plot",
	station = "breadboard",
	xp = 50,
	coins = 30,
	brief = "Power the Lamp Post part on your workshop bench and watch the lamp on your plot switch on.",
	steps = {
		"Pick Lamp Post from YOUR PLOT in the parts list.",
		"Place it so its + leg sits in a column fed from the red rail, and its − leg in a column wired to the blue rail.",
		"Turn the power supply on.",
	},
	hints = { "The Lamp Post has its own resistance, so it needs no extra resistor.", "Your workshop bench is in the Collaboration Hall." },
	checks = { { type = "uses", types = { "world_lamp" } }, { type = "loadDriven", kind = "worldLamp" } },
})
m({
	id = "t0_plot_gate",
	tier = 0,
	title = "Doorbell Gate",
	station = "breadboard",
	xp = 60,
	coins = 40,
	brief = "Make your plot's gate open only while a push button is held.",
	steps = { "Put a push button in series with the Gate Opener part.", "Hold the button: the gate lifts. Let go: it drops." },
	hints = { "Tactile buttons straddle the centre channel. Pressing joins the left pins to the right pins." },
	checks = {
		{ type = "uses", types = { "world_gate", "button" }, min = 2 },
		{
			type = "inputControls",
			input = "button",
			prop = "pressed",
			a = false,
			b = true,
			outputKind = "worldGate",
			text = "The gate doesn't respond to the button",
		},
	},
})
m({
	id = "t0_ohms_law",
	tier = 0,
	title = "Ohm's Law Calibration",
	station = "breadboard",
	xp = 60,
	brief = "Set an LED current between 8 and 12 mA. Use I = (Vs − Vf) / R to choose the resistor.",
	steps = {
		"With 5 V and a red LED (Vf ≈ 1.8 V), R ≈ (5 − 1.8) / 0.010 ≈ 320 Ω.",
		"Measure with the multimeter in current mode, or read the LED's tooltip.",
	},
	checks = { { type = "ledLit", min = 1, current = { 0.008, 0.012 } } },
})
m({
	id = "t0_series",
	tier = 0,
	title = "Series String",
	station = "breadboard",
	brief = "Light two LEDs in series from one resistor. In a series circuit the same current flows through every part.",
	hints = { "Two red LEDs need ~3.6 V. 5 V leaves 1.4 V for the resistor." },
	checks = { { type = "seriesLeds", count = 2 } },
})
m({
	id = "t0_parallel",
	tier = 0,
	title = "Parallel Indicators",
	station = "breadboard",
	brief = "Light three LEDs in parallel. Parallel branches share the same voltage.",
	hints = { "Real designs give each LED its own resistor; the check accepts either." },
	checks = { { type = "parallelLeds", count = 3 } },
})
m({
	id = "t0_divider",
	tier = 0,
	title = "Voltage Divider",
	station = "breadboard",
	xp = 70,
	brief = "Make a node at 2.4–2.6 V from the 5 V supply with two resistors. Vout = Vin · R2 / (R1 + R2).",
	checks = { { type = "divider", min = 2.4, max = 2.6 } },
})
m({
	id = "t0_button",
	tier = 0,
	title = "Push-to-Light",
	station = "breadboard",
	brief = "Make an LED that lights only while a push button is pressed.",
	hints = { "Tactile buttons straddle the centre channel. Pressing joins the left pins to the right pins." },
	checks = { { type = "uses", types = { "button" } }, { type = "inputControls", input = "button", prop = "pressed", a = false, b = true } },
})
m({
	id = "t0_switch",
	tier = 0,
	title = "Two-Way Selector",
	station = "breadboard",
	brief = "Use a slide switch to choose between a red and a green LED.",
	checks = { { type = "uses", types = { "switch_slide" } }, { type = "inputControls", input = "switch_slide", prop = "position", a = 0, b = 1 } },
})

----------------------------------------------------------------- Tier 1 — Soldering & PCB assembly
m({
	id = "t1_first_joint",
	tier = 1,
	skill = "soldering",
	title = "First Joints",
	station = "solder",
	xp = 80,
	coins = 50,
	brief = "Solder the LED practice board. Heat the pad and lead together, feed solder, then remove the iron.",
	steps = {
		"Pick the LED Practice Board.",
		"Place each part on its footprint.",
		"Hold the iron on a joint until the pad is hot, feed solder, release.",
		"Inspect with the magnifier, rework weak joints, then run the board tester.",
	},
	checks = { { type = "solderBoard", template = "led_practice", minQuality = 60 } },
})
m({
	id = "t1_timer_board",
	tier = 1,
	skill = "soldering",
	title = "Timer Board Assembly",
	station = "solder",
	xp = 110,
	coins = 70,
	brief = "Assemble the 555 timer kit with every joint rated at least acceptable.",
	checks = { { type = "solderBoard", template = "timer_kit", minQuality = 75 } },
})
m({
	id = "t1_repair",
	tier = 1,
	skill = "debugging",
	title = "Field Repair",
	station = "solder",
	xp = 120,
	coins = 80,
	brief = "A customer's alarm board fails its test. Find the cold joints and the bridge, rework them and re-test.",
	checks = { { type = "solderBoard", template = "repair_alarm", minQuality = 70 } },
})
m({
	id = "t1_fused",
	tier = 1,
	title = "Protected Power Indicator",
	station = "breadboard",
	brief = "Build a power indicator that has a fuse in series with the supply and nothing that fails.",
	checks = { { type = "uses", types = { "fuse" } }, { type = "ledLit", min = 1 }, { type = "noFailures" } },
})

----------------------------------------------------------------- Tier 2 — Analog electronics
m({
	id = "t2_rc",
	tier = 2,
	skill = "analog",
	title = "RC Time Constant",
	station = "breadboard",
	xp = 90,
	coins = 60,
	brief = "Charge a capacitor through a resistor with τ = R·C between 0.8 s and 1.2 s. Watch it on the oscilloscope.",
	hints = { "10 kΩ × 100 µF = 1 s." },
	checks = { { type = "capacitorTau", min = 0.8, max = 1.2 } },
})
m({
	id = "t2_555",
	tier = 2,
	skill = "analog",
	title = "555 Astable Blinker",
	station = "breadboard",
	xp = 140,
	coins = 90,
	brief = "Blink an LED at 0.5–3 Hz with a 555 timer and no microcontroller. f ≈ 1.44 / ((R1 + 2·R2) · C).",
	checks = { { type = "uses", types = { "timer_555" } }, { type = "oscillates", minHz = 0.5, maxHz = 3, seconds = 4 } },
})
m({
	id = "t2_transistor",
	tier = 2,
	skill = "analog",
	title = "Transistor Switch",
	station = "breadboard",
	xp = 100,
	brief = "Use a button and an NPN transistor (with a base resistor) to switch a DC motor.",
	checks = {
		{ type = "uses", types = { "npn", "nmos", "nmos_power" } },
		{ type = "inputControls", input = "button", prop = "pressed", a = false, b = true },
		{ type = "loadDriven", kind = "motor", viaSwitch = true },
	},
})
m({
	id = "t2_night_light",
	tier = 2,
	skill = "analog",
	title = "Automatic Night Light",
	station = "breadboard",
	xp = 120,
	brief = "An LED must switch on when it gets dark. Use an LDR divider feeding a transistor or comparator.",
	checks = {
		{ type = "uses", types = { "ldr" } },
		{
			type = "inputControls",
			input = "ldr",
			prop = "light",
			a = 0.95,
			b = 0.05,
			text = "The LED should be on in the dark (light 5%) and off in bright light (95%)",
		},
	},
})
m({
	id = "t2_regulator",
	tier = 2,
	skill = "analog",
	title = "5 V Rail From 9 V",
	station = "breadboard",
	xp = 100,
	brief = "Power an LED load from a 9 V battery through a 7805 regulator.",
	checks = { { type = "uses", types = { "battery_9v" } }, { type = "regulator", vout = 5, minLoad = 0.005 } },
})
m({
	id = "t2_amp",
	tier = 2,
	skill = "analog",
	title = "Gain of Three",
	station = "breadboard",
	xp = 160,
	coins = 110,
	brief = "Build a non-inverting amplifier with gain 3 (Rf / Rg = 2). Feed IN1+ from the function generator (0.4 Vpp sine, 1.5 V offset).",
	hints = { "Gain = 1 + Rf/Rg. Try Rf = 22 kΩ, Rg = 10 kΩ (≈ 3.2) or 2.2 k / 1 k." },
	checks = { { type = "uses", types = { "opamp_358" } }, { type = "opampGain", gain = 3, tol = 0.12, inputPP = 0.4, offset = 1.5 } },
})
m({
	id = "t2_relay",
	tier = 2,
	skill = "analog",
	title = "Relay Controller",
	station = "breadboard",
	xp = 110,
	brief = "Use a button to energise a relay that switches a lamp (LED) on its NO contact. Add a flyback diode across the coil.",
	checks = {
		{ type = "uses", types = { "relay" } },
		{ type = "uses", types = { "diode" }, text = "Add a flyback diode across the relay coil" },
		{ type = "inputControls", input = "button", prop = "pressed", a = false, b = true },
	},
})

----------------------------------------------------------------- Tier 3 — Embedded systems
local BLINK = "// Blink the LED on pin 13\nvoid setup() {\n  pinMode(13, OUTPUT);\n}\n\nvoid loop() {\n  // your code here\n}\n"
m({
	id = "t3_blink",
	tier = 3,
	skill = "embedded",
	title = "Hello, Blink",
	station = "embedded",
	xp = 100,
	coins = 60,
	brief = "Program the Volta Uno to blink an external LED (with resistor) at 1 Hz.",
	starter = { lang = "clite", code = BLINK },
	checks = { { type = "oscillates", program = true, minHz = 0.8, maxHz = 1.25, seconds = 4 } },
})
m({
	id = "t3_button",
	tier = 3,
	skill = "embedded",
	title = "Read a Button",
	station = "embedded",
	xp = 110,
	brief = "Light an LED from code while a button on an INPUT_PULLUP pin is pressed.",
	starter = {
		lang = "clite",
		code = "void setup() {\n  pinMode(2, INPUT_PULLUP);\n  pinMode(13, OUTPUT);\n}\n\nvoid loop() {\n  int pressed = digitalRead(2) == LOW;\n  // ...\n}\n",
	},
	checks = { { type = "inputControls", input = "button", prop = "pressed", a = false, b = true, program = true, seconds = 0.6 } },
})
m({
	id = "t3_fade",
	tier = 3,
	skill = "embedded",
	title = "PWM Breathing Light",
	station = "embedded",
	xp = 120,
	brief = "Fade an LED up and down with analogWrite on a PWM pin (3, 5, 6, 9, 10, 11).",
	checks = { { type = "pwmLevels", min = 5, seconds = 4 } },
})
m({
	id = "t3_rgb",
	tier = 3,
	skill = "embedded",
	title = "Colour Cycler",
	station = "embedded",
	xp = 120,
	brief = "Cycle an RGB LED through at least three colours.",
	checks = { { type = "rgbColors", min = 3, seconds = 5 } },
})
m({
	id = "t3_temp",
	tier = 3,
	skill = "embedded",
	title = "Temperature Monitor",
	station = "embedded",
	xp = 140,
	coins = 90,
	brief = "Read the analog temperature sensor and print °C to the Serial monitor. °C = (V − 0.5) × 100.",
	starter = {
		lang = "clite",
		code = "void setup() {\n  Serial.begin(9600);\n}\n\nvoid loop() {\n  int raw = analogRead(A0);\n  float volts = raw * 5.0 / 1023.0;\n  // convert and print\n  delay(500);\n}\n",
	},
	checks = { { type = "serialTracks", input = "tmp36", prop = "temperature", a = 20, b = 35, minDelta = 8 } },
})
m({
	id = "t3_servo",
	tier = 3,
	skill = "embedded",
	title = "Servo Sweep",
	station = "embedded",
	xp = 120,
	brief = "Sweep a servo from 0° to 180° and back.",
	checks = { { type = "servoSweep", range = 160 } },
})
m({
	id = "t3_lcd",
	tier = 3,
	skill = "embedded",
	title = "Display Data",
	station = "embedded",
	xp = 130,
	brief = "Show 'CircuitVerse' on the first line of a 16×2 I²C LCD (SDA = A4, SCL = A5).",
	checks = { { type = "lcdShows", text = "CircuitVerse" } },
})
m({
	id = "t3_traffic",
	tier = 3,
	skill = "embedded",
	title = "Traffic Light State Machine",
	station = "embedded",
	xp = 160,
	coins = 100,
	brief = "Drive red, yellow and green LEDs through a traffic-light sequence. Use a state variable and a switch statement.",
	checks = { { type = "trafficLight", seconds = 12 } },
})
m({
	id = "t3_motor",
	tier = 3,
	skill = "embedded",
	title = "Motor Speed Control",
	station = "embedded",
	xp = 150,
	brief = "Drive a DC motor through a MOSFET from a PWM pin. Never power a motor straight from a GPIO.",
	checks = { { type = "loadDriven", kind = "motor", program = true, viaSwitch = true } },
})
m({
	id = "t3_alarm",
	tier = 3,
	skill = "embedded",
	title = "Motion Alarm",
	station = "embedded",
	xp = 160,
	coins = 110,
	brief = "Sound a buzzer only while the PIR sensor detects motion.",
	checks = { { type = "inputControls", input = "pir", prop = "motion", a = false, b = true, program = true, seconds = 0.8 } },
})

----------------------------------------------------------------- Tier 4 — Computing & SBCs
m({
	id = "t4_pi_blink",
	tier = 4,
	skill = "computing",
	title = "GPIO from Python",
	station = "pi",
	xp = 140,
	coins = 90,
	brief = "On the Volta Pi, write a PyLite program that blinks an LED on GPIO17 at about 1 Hz. Run it from the terminal.",
	checks = { { type = "oscillates", program = true, minHz = 0.6, maxHz = 1.5, seconds = 5 } },
})
m({
	id = "t4_logger",
	tier = 4,
	skill = "computing",
	title = "Data Logger",
	station = "pi",
	xp = 170,
	coins = 110,
	brief = "Log at least 5 readings from the I²C environment sensor to /home/volta/log.csv.",
	checks = { { type = "piFile", path = "/home/volta/log.csv", minLines = 5, seconds = 6 } },
})
m({
	id = "t4_network",
	tier = 4,
	skill = "computing",
	title = "Telemetry Uplink",
	station = "pi",
	xp = 160,
	brief = "Send at least 3 sensor messages over the simulated network with net.send('lab', ...).",
	checks = { { type = "netSends", min = 3, seconds = 4 } },
})

----------------------------------------------------------------- Tier 5 — Digital logic & computer engineering
local function xor(a, b)
	return (a ~= b) and 1 or 0
end
m({
	id = "t5_half_adder",
	tier = 5,
	skill = "digital",
	title = "Half Adder",
	station = "logic",
	xp = 130,
	coins = 80,
	brief = "Build a half adder from gates. Inputs a, b; outputs sum and carry.",
	checks = {
		{
			type = "truthTable",
			inputs = { "a", "b" },
			outputs = { "carry", "sum" },
			fn = function(i)
				return { sum = xor(i.a, i.b), carry = i.a * i.b }
			end,
		},
	},
})
m({
	id = "t5_full_adder",
	tier = 5,
	skill = "digital",
	title = "Full Adder",
	station = "logic",
	xp = 160,
	brief = "Inputs a, b, cin; outputs s and cout. Hint: two half adders and an OR gate.",
	checks = {
		{
			type = "truthTable",
			inputs = { "a", "b", "cin" },
			outputs = { "cout", "s" },
			fn = function(i)
				local t = i.a + i.b + i.cin
				return { s = t % 2, cout = t >= 2 and 1 or 0 }
			end,
		},
	},
})
m({
	id = "t5_mux",
	tier = 5,
	skill = "digital",
	title = "2:1 Multiplexer from Gates",
	station = "logic",
	xp = 140,
	brief = "Inputs a, b, sel → y = sel ? b : a. Use only AND, OR and NOT gates.",
	checks = {
		{
			type = "truthTable",
			inputs = { "a", "b", "sel" },
			outputs = { "y" },
			fn = function(i)
				return { y = i.sel == 1 and i.b or i.a }
			end,
		},
	},
})
m({
	id = "t5_alu",
	tier = 5,
	skill = "digital",
	title = "OHM-8 Program: Countdown",
	station = "cpu",
	xp = 200,
	coins = 140,
	brief = "Write an OHM-8 assembly program that outputs 3, 2, 1, 0 on the output port and halts.",
	starter = { lang = "asm", code = "; OHM-8 assembly\n        LDI #3\nloop:   OUT\n        ; ...\n        HLT\n" },
	checks = { { type = "cpuProgram", outputs = { 3, 2, 1, 0 } } },
})
m({
	id = "t5_fib",
	tier = 5,
	skill = "digital",
	title = "OHM-8: Fibonacci",
	station = "cpu",
	xp = 260,
	coins = 180,
	brief = "Output the Fibonacci numbers 1, 2, 3, 5, 8, 13 on the OHM-8 output port, then halt.",
	checks = { { type = "cpuProgram", outputs = { 1, 2, 3, 5, 8, 13 }, maxCycles = 6000 } },
})

----------------------------------------------------------------- Tier 6 — FPGA engineering
m({
	id = "t6_led",
	tier = 6,
	skill = "fpga",
	title = "Switches to LEDs",
	station = "fpga",
	xp = 150,
	coins = 100,
	brief = "Write a VeriLite module `top` whose 8 LEDs show the 8 switches inverted: led = ~sw.",
	starter = { lang = "verilite", code = "module top(input clk, input [7:0] sw, output [7:0] led);\n  // assign led = ...\nendmodule\n" },
	checks = {
		{
			type = "hdlVectors",
			top = "top",
			ports = { "sw", "led" },
			vectors = {
				{ set = { sw = 0 }, expect = { led = 255 } },
				{ set = { sw = 0x0F }, expect = { led = 0xF0 } },
				{ set = { sw = 0xA5 }, expect = { led = 0x5A } },
			},
		},
	},
})
m({
	id = "t6_counter",
	tier = 6,
	skill = "fpga",
	title = "Binary Counter",
	station = "fpga",
	xp = 180,
	coins = 120,
	brief = "An 8-bit counter on the LEDs that increments every clock and clears while btn[0] is held.",
	checks = {
		{
			type = "hdlVectors",
			top = "top",
			ports = { "clk", "btn", "led" },
			vectors = {
				{ set = { btn = 1 }, clocks = 1, expect = { led = 0 } },
				{ set = { btn = 0 }, clocks = 5, expect = { led = 5 } },
				{ clocks = 251, expect = { led = 0 } },
			},
		},
	},
})
m({
	id = "t6_divider",
	tier = 6,
	skill = "fpga",
	title = "Clock Divider",
	station = "fpga",
	xp = 190,
	brief = "Make led[0] toggle every 4 clock cycles (a divide-by-8 clock). Reset the divider while btn[0] is pressed.",
	checks = {
		{
			type = "hdlVectors",
			top = "top",
			ports = { "clk", "btn", "led" },
			vectors = {
				{ set = { btn = 1 }, clocks = 1, expect = { led = 0 } },
				{ set = { btn = 0 }, clocks = 3, expect = { led = 0 } },
				{ clocks = 1, expect = { led = 1 } },
				{ clocks = 3, expect = { led = 1 } },
				{ clocks = 1, expect = { led = 0 } },
			},
		},
	},
})
m({
	id = "t6_fsm",
	tier = 6,
	skill = "fpga",
	title = "Traffic FSM in Hardware",
	station = "fpga",
	xp = 240,
	coins = 160,
	brief = "Implement a 3-state FSM: GREEN (led = 1) for 4 clocks, YELLOW (led = 2) for 2, RED (led = 4) for 4, repeat. btn[0] resets to GREEN.",
	checks = {
		{
			type = "hdlVectors",
			top = "top",
			ports = { "clk", "btn", "led" },
			vectors = {
				{ set = { btn = 1 }, clocks = 1, expect = { led = 1 } },
				{ set = { btn = 0 }, clocks = 3, expect = { led = 1 } },
				{ clocks = 1, expect = { led = 2 } },
				{ clocks = 2, expect = { led = 4 } },
				{ clocks = 3, expect = { led = 4 } },
				{ clocks = 1, expect = { led = 1 } },
			},
		},
	},
})
m({
	id = "t6_seven",
	tier = 6,
	skill = "fpga",
	title = "Hex Display Driver",
	station = "fpga",
	xp = 200,
	brief = "Show sw[3:0] as a hex digit on seg[6:0] ({g,f,e,d,c,b,a}, active high). You may use the ohm_hex7 library module.",
	checks = {
		{
			type = "hdlVectors",
			top = "top",
			ports = { "sw", "seg" },
			vectors = {
				{ set = { sw = 0 }, expect = { seg = 0x3F } },
				{ set = { sw = 1 }, expect = { seg = 0x06 } },
				{ set = { sw = 0xA }, expect = { seg = 0x77 } },
			},
		},
	},
})

----------------------------------------------------------------- Tier 7 — PCB engineering
m({
	id = "t7_indicator_pcb",
	tier = 7,
	skill = "pcb",
	title = "Indicator PCB",
	station = "pcb",
	xp = 180,
	coins = 120,
	brief = "Lay out and route the LED indicator board on a single layer with zero DRC errors, then manufacture it.",
	checks = { { type = "pcbDesign", template = "indicator", manufactured = true, maxLayers = 1 } },
})
m({
	id = "t7_sensor_pcb",
	tier = 7,
	skill = "pcb",
	title = "Sensor Breakout PCB",
	station = "pcb",
	xp = 220,
	coins = 150,
	brief = "Route the light-sensor breakout (LDR divider + header). Two layers allowed.",
	checks = { { type = "pcbDesign", template = "sensor_breakout", manufactured = true } },
})
m({
	id = "t7_mcu_pcb",
	tier = 7,
	skill = "pcb",
	title = "Microcontroller Board",
	station = "pcb",
	xp = 300,
	coins = 220,
	brief = "Route the minimal microcontroller board: MCU, regulator, decoupling caps, status LED and header.",
	checks = { { type = "pcbDesign", template = "mcu_board", manufactured = true } },
})

----------------------------------------------------------------- Tier 8 — Advanced systems
m({
	id = "t8_weather",
	tier = 8,
	skill = "computing",
	title = "Weather Station",
	station = "pi",
	xp = 320,
	coins = 250,
	brief = "Combine the environment sensor, an OLED and a log file: log 8 readings and keep the display updated.",
	checks = { { type = "piFile", path = "/home/volta/weather.csv", minLines = 8, seconds = 10 } },
})
m({
	id = "t8_cpu_io",
	tier = 8,
	skill = "digital",
	title = "OHM-8 Input Doubler",
	station = "cpu",
	xp = 300,
	coins = 220,
	brief = "Read the input port (value 21), output it doubled (42), then halt.",
	checks = { { type = "cpuProgram", input = 21, outputs = { 42 } } },
})
m({
	id = "t8_fpga_datapath",
	tier = 8,
	skill = "fpga",
	title = "Accumulator Datapath",
	station = "fpga",
	xp = 340,
	coins = 260,
	brief = "Module `top`: on each clock, if btn[1] add sw to an 8-bit accumulator shown on led; btn[0] clears it.",
	checks = {
		{
			type = "hdlVectors",
			top = "top",
			ports = { "clk", "btn", "sw", "led" },
			vectors = {
				{ set = { btn = 1, sw = 0 }, clocks = 1, expect = { led = 0 } },
				{ set = { btn = 2, sw = 10 }, clocks = 3, expect = { led = 30 } },
				{ set = { btn = 0, sw = 99 }, clocks = 2, expect = { led = 30 } },
				{ set = { btn = 2, sw = 250 }, clocks = 1, expect = { led = 24 } },
			},
		},
	},
})

Missions.List = list
Missions.ById = {}
for _, def in ipairs(list) do
	Missions.ById[def.id] = def
end

function Missions.ForTier(tier: number)
	local out = {}
	for _, def in ipairs(list) do
		if def.tier == tier then table.insert(out, def) end
	end
	return out
end

----------------------------------------------------------------- contracts (procedural)
-- Contracts are generated from templates with seeded parameters, then verified like missions.
Missions.ContractTemplates = {
	function(rng)
		local vs = ({ 3, 5, 9, 12 })[rng:NextInteger(1, 4)]
		local ma = rng:NextInteger(6, 18)
		return {
			company = "Lumen & Sons",
			title = string.format("%d V status lamp (%d mA)", vs, ma),
			station = "breadboard",
			tier = 0,
			brief = string.format("Set the PSU to %d V and light an LED at %d mA ± 2 mA.", vs, ma),
			skill = "circuits",
			checks = { { type = "ledLit", min = 1, current = { (ma - 2) / 1000, (ma + 2) / 1000 } } },
			xp = 60,
			coins = 60 + vs * 3,
		}
	end,
	function(rng)
		local target = ({ 1.5, 2.0, 3.3, 3.0 })[rng:NextInteger(1, 4)]
		return {
			company = "Northline Sensors",
			title = string.format("%.1f V reference divider", target),
			station = "breadboard",
			tier = 0,
			brief = string.format("From the 5 V supply, make a %.1f V (± 0.1 V) node with resistors.", target),
			skill = "circuits",
			checks = { { type = "divider", min = target - 0.1, max = target + 0.1 } },
			xp = 70,
			coins = 75,
		}
	end,
	function(rng)
		local lo = ({ 0.5, 1, 2 })[rng:NextInteger(1, 3)]
		return {
			company = "Beacon Robotics",
			title = string.format("Beacon blinker %.1f–%.1f Hz", lo, lo * 2),
			station = "breadboard",
			tier = 2,
			brief = "Build a 555-based beacon that blinks in the requested band. No microcontroller.",
			skill = "analog",
			checks = { { type = "uses", types = { "timer_555" } }, { type = "oscillates", minHz = lo, maxHz = lo * 2, seconds = 5 } },
			xp = 140,
			coins = 140,
		}
	end,
	function(rng)
		local hz = ({ 0.5, 1, 2 })[rng:NextInteger(1, 3)]
		return {
			company = "Kestrel Devices",
			title = string.format("Firmware: %.1f Hz heartbeat", hz),
			station = "embedded",
			tier = 3,
			brief = string.format("Program a heartbeat LED at %.1f Hz (± 15%%).", hz),
			skill = "embedded",
			checks = { { type = "oscillates", program = true, minHz = hz * 0.85, maxHz = hz * 1.15, seconds = 5 } },
			xp = 120,
			coins = 130,
		}
	end,
	function(rng)
		local k = rng:NextInteger(2, 6)
		return {
			company = "Gatekeeper Logic",
			title = string.format("Multiply-by-%d datapath", k),
			station = "fpga",
			tier = 6,
			brief = string.format("Module `top`: led = sw * %d (8-bit result).", k),
			skill = "fpga",
			checks = {
				{
					type = "hdlVectors",
					top = "top",
					ports = { "sw", "led" },
					vectors = {
						{ set = { sw = 3 }, expect = { led = (3 * k) % 256 } },
						{ set = { sw = 40 }, expect = { led = (40 * k) % 256 } },
					},
				},
			},
			xp = 180,
			coins = 180,
		}
	end,
}

function Missions.GenerateContracts(seed: number, maxTier: number, count: number)
	local rng = Random.new(seed)
	local out = {}
	local guard = 0
	while #out < count and guard < 50 do
		guard += 1
		local tpl = Missions.ContractTemplates[rng:NextInteger(1, #Missions.ContractTemplates)]
		local c = tpl(rng)
		if c.tier <= maxTier then
			c.id = "contract_" .. seed .. "_" .. #out + 1
			c.contract = true
			table.insert(out, c)
		end
	end
	return out
end

return Missions
