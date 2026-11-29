-- CircuitVerse ComponentRegistry
-- Data-driven definitions for every electronic component. The circuit solver, the editor,
-- the 3D renderer, the shop and the inventory all read from this one table, so adding a
-- component means adding one entry here (plus a sim model in CircuitSolver if it needs new physics).
--
-- Pin offsets are in breadboard grid units relative to the anchor hole (x = column, y = row index).
-- `straddle` parts (DIP chips, tactile buttons, 7-seg) must sit across the centre channel (anchor row e).
-- `offboard` parts live beside the breadboard; their pins are addressed as "<instanceId>:<pin>".
-- `tier` is the engineering tier that introduces the part (Config.Tiers). Sandbox ignores it.

local Registry = {}
Registry.Defs = {}
Registry.Order = {}

Registry.Categories = {
	{ id = "world", name = "Your Plot (world devices)" },
	{ id = "passive", name = "Passive" },
	{ id = "semiconductor", name = "Semiconductors" },
	{ id = "ic", name = "Integrated Circuits" },
	{ id = "sensor", name = "Sensors" },
	{ id = "output", name = "Outputs" },
	{ id = "input", name = "Switches & Inputs" },
	{ id = "power", name = "Power" },
	{ id = "computing", name = "Computing Boards" },
}

local function add(def)
	assert(def.id and def.pins and def.sim, "bad component def")
	def.props = def.props or {}
	def.price = def.price or 5
	def.tier = def.tier or 0
	def.color = def.color or Color3.fromRGB(120, 120, 130)
	def.interfaces = def.interfaces or {}
	Registry.Defs[def.id] = def
	table.insert(Registry.Order, def.id)
	return def
end

local function row(names, dy)
	local p = {}
	for i, n in ipairs(names) do
		table.insert(p, { name = n, dx = i - 1, dy = dy or 0 })
	end
	return p
end

-- DIP package: pins 1..n/2 along the bottom (row f, dy=+1) left->right, the rest along the top right->left.
local function dip(names)
	local n = #names
	local half = n // 2
	local p = {}
	for i = 1, half do
		table.insert(p, { name = names[i], dx = i - 1, dy = 1, num = i })
	end
	for i = half + 1, n do
		table.insert(p, { name = names[i], dx = n - i, dy = 0, num = i })
	end
	return p
end

local function two(a, b, span)
	return { { name = a, dx = 0, dy = 0 }, { name = b, dx = span or 1, dy = 0 } }
end

----------------------------------------------------------------- World devices
-- Electrically ordinary loads (a resistance with an on-threshold), but on a personal workshop bench they drive
-- real objects next to it: PlotDevices simulates plot benches on the server, so every visitor sees them.
add({
	id = "world_lamp",
	name = "Lamp Post",
	category = "world",
	sim = "load",
	loadKind = "worldLamp",
	world = true,
	pins = two("+", "-", 2),
	props = { resistance = 100, threshold = 0.01 },
	color = Color3.fromRGB(253, 224, 71),
	price = 2,
	desc = "Lights the lamp post on your plot. 100 Ω: wire it straight across the rails, or through a switch.",
})
add({
	id = "world_fan",
	name = "Plot Fan",
	category = "world",
	sim = "load",
	loadKind = "worldFan",
	world = true,
	pins = two("+", "-", 2),
	props = { resistance = 50, threshold = 0.02 },
	color = Color3.fromRGB(125, 211, 252),
	price = 3,
	desc = "Spins the big fan on your plot. More voltage, more speed.",
})
add({
	id = "world_gate",
	name = "Gate Opener",
	category = "world",
	sim = "load",
	loadKind = "worldGate",
	world = true,
	pins = two("+", "-", 2),
	props = { resistance = 60, threshold = 0.04 },
	color = Color3.fromRGB(167, 139, 250),
	price = 3,
	desc = "A solenoid that lifts your plot's gate while current flows. Put a push button in series to make a doorbell-style opener.",
})

----------------------------------------------------------------- Tier 0: fundamentals
add({
	id = "resistor",
	name = "Resistor",
	category = "passive",
	sim = "resistor",
	pins = two("1", "2", 3),
	props = { resistance = 220, powerRating = 0.25 },
	propOptions = { resistance = { 10, 47, 100, 220, 330, 470, 1000, 2200, 4700, 10000, 22000, 47000, 100000, 1000000 } },
	color = Color3.fromRGB(214, 190, 140),
	price = 1,
	desc = "Limits current (Ohm's law V = I·R). 1/4 W rating: exceed it and it burns.",
})
add({
	id = "potentiometer",
	name = "Potentiometer",
	category = "input",
	sim = "pot",
	pins = row({ "A", "W", "B" }),
	props = { resistance = 10000, position = 0.5 },
	propOptions = { resistance = { 1000, 10000, 100000 } },
	color = Color3.fromRGB(40, 90, 200),
	price = 4,
	interactive = "slider",
	desc = "Variable resistor / voltage divider. Wiper W moves between A and B.",
})
add({
	id = "capacitor_ceramic",
	name = "Ceramic Capacitor",
	category = "passive",
	sim = "capacitor",
	pins = two("1", "2", 1),
	props = { capacitance = 100e-9, maxVoltage = 50 },
	propOptions = { capacitance = { 10e-9, 100e-9, 1e-6 } },
	color = Color3.fromRGB(230, 170, 60),
	price = 1,
	desc = "Non-polarised capacitor for decoupling and filters.",
})
add({
	id = "diode",
	name = "Diode 1N4148",
	category = "semiconductor",
	sim = "diode",
	pins = two("A", "K", 3),
	props = { vf = 0.7, rs = 1, maxCurrent = 0.3 },
	color = Color3.fromRGB(180, 60, 60),
	price = 1,
	desc = "Conducts from anode (A) to cathode (K, the banded end) once ~0.7 V forward.",
})
for _, led in ipairs({
	{ "led_red", "Red LED", Color3.fromRGB(255, 40, 40), 1.8 },
	{ "led_green", "Green LED", Color3.fromRGB(40, 255, 80), 2.1 },
	{ "led_yellow", "Yellow LED", Color3.fromRGB(255, 220, 40), 2.0 },
	{ "led_blue", "Blue LED", Color3.fromRGB(60, 120, 255), 3.0 },
	{ "led_white", "White LED", Color3.fromRGB(245, 245, 255), 3.0 },
}) do
	add({
		id = led[1],
		name = led[2],
		category = "output",
		sim = "led",
		pins = two("A", "K", 1),
		props = { vf = led[4], rs = 15, maxCurrent = 0.03, burnCurrent = 0.06 },
		color = led[3],
		glow = led[3],
		price = 1,
		desc = "Light-emitting diode. Long leg = anode. Needs a series resistor (~20 mA max).",
	})
end
add({
	id = "button",
	name = "Tactile Push Button",
	category = "input",
	sim = "button",
	straddle = true,
	pins = { { name = "A1", dx = 0, dy = 0 }, { name = "B1", dx = 2, dy = 0 }, { name = "A2", dx = 0, dy = 1 }, { name = "B2", dx = 2, dy = 1 } },
	props = { pressed = false },
	color = Color3.fromRGB(50, 50, 55),
	price = 1,
	interactive = "momentary",
	desc = "Momentary switch. A1-A2 and B1-B2 are always joined; pressing joins A to B.",
})
add({
	id = "switch_slide",
	name = "Slide Switch (SPDT)",
	category = "input",
	sim = "spdt",
	pins = row({ "A", "COM", "B" }),
	props = { position = 0 },
	color = Color3.fromRGB(70, 70, 80),
	price = 1,
	interactive = "toggle",
	desc = "COM connects to A (position 0) or B (position 1).",
})
add({
	id = "battery_9v",
	name = "9V Battery",
	category = "power",
	sim = "battery",
	pins = two("+", "-", 1),
	props = { voltage = 9, internalResistance = 1.5, maxCurrent = 2 },
	color = Color3.fromRGB(60, 60, 70),
	price = 3,
	desc = "9 V battery with ~1.5 Ω internal resistance.",
})
add({
	id = "battery_aa2",
	name = "2×AA Pack (3V)",
	category = "power",
	sim = "battery",
	pins = two("+", "-", 1),
	props = { voltage = 3, internalResistance = 0.3, maxCurrent = 2 },
	color = Color3.fromRGB(40, 40, 40),
	price = 2,
	desc = "Two AA cells in series.",
})
add({
	id = "fuse",
	name = "Fuse",
	category = "passive",
	sim = "fuse",
	pins = two("1", "2", 2),
	props = { rating = 0.5 },
	propOptions = { rating = { 0.1, 0.25, 0.5, 1, 2 } },
	color = Color3.fromRGB(200, 200, 210),
	price = 2,
	tier = 1,
	desc = "Blows open when current exceeds its rating. Protects your circuit.",
})
add({
	id = "buzzer",
	name = "Piezo Buzzer",
	category = "output",
	sim = "load",
	loadKind = "buzzer",
	pins = two("+", "-", 2),
	props = { resistance = 40, threshold = 0.005 },
	color = Color3.fromRGB(20, 20, 20),
	price = 2,
	tier = 1,
	desc = "Makes sound when driven; tone() sets the pitch.",
})

----------------------------------------------------------------- Tier 2: analog
add({
	id = "capacitor_elec",
	name = "Electrolytic Capacitor",
	category = "passive",
	sim = "capacitor",
	pins = two("+", "-", 1),
	props = { capacitance = 100e-6, maxVoltage = 25, polarized = true },
	propOptions = { capacitance = { 1e-6, 10e-6, 100e-6, 470e-6, 1000e-6 } },
	color = Color3.fromRGB(30, 60, 140),
	price = 2,
	tier = 2,
	desc = "Polarised capacitor. Reverse it or exceed its voltage and it fails.",
})
add({
	id = "inductor",
	name = "Inductor",
	category = "passive",
	sim = "inductor",
	pins = two("1", "2", 2),
	props = { inductance = 10e-3, resistance = 2 },
	color = Color3.fromRGB(60, 120, 60),
	price = 3,
	tier = 2,
	desc = "Stores energy in a magnetic field; resists changes in current.",
})
add({
	id = "transformer",
	name = "Signal Transformer",
	category = "passive",
	sim = "transformer",
	straddle = true,
	pins = { { name = "P1", dx = 0, dy = 1 }, { name = "P2", dx = 2, dy = 1 }, { name = "S1", dx = 2, dy = 0 }, { name = "S2", dx = 0, dy = 0 } },
	props = { ratio = 0.5 },
	color = Color3.fromRGB(90, 90, 100),
	price = 8,
	tier = 2,
	desc = "Ideal coupling S = ratio·P (simplified: no core losses, also passes DC).",
})
add({
	id = "zener",
	name = "Zener Diode 5.1V",
	category = "semiconductor",
	sim = "zener",
	pins = two("A", "K", 3),
	props = { vf = 0.7, vz = 5.1, rs = 5, maxCurrent = 0.1 },
	color = Color3.fromRGB(200, 120, 60),
	price = 2,
	tier = 2,
	desc = "Conducts in reverse at its Zener voltage: a simple voltage reference.",
})
add({
	id = "led_rgb",
	name = "RGB LED (common cathode)",
	category = "output",
	sim = "rgbled",
	pins = row({ "R", "K", "G", "B" }),
	props = { rs = 15, burnCurrent = 0.06 },
	color = Color3.fromRGB(240, 240, 250),
	price = 3,
	tier = 2,
	desc = "Three LEDs (R 1.9 V, G 2.8 V, B 2.9 V) sharing one cathode.",
})
add({
	id = "npn",
	name = "NPN Transistor 2N3904",
	category = "semiconductor",
	sim = "npn",
	pins = row({ "E", "B", "C" }),
	props = { beta = 150, vbe = 0.65 },
	color = Color3.fromRGB(30, 30, 30),
	price = 2,
	tier = 2,
	desc = "Current-controlled switch/amplifier: Ic ≈ β·Ib until saturation.",
})
add({
	id = "pnp",
	name = "PNP Transistor 2N3906",
	category = "semiconductor",
	sim = "pnp",
	pins = row({ "E", "B", "C" }),
	props = { beta = 150, vbe = 0.65 },
	color = Color3.fromRGB(30, 30, 30),
	price = 2,
	tier = 2,
	desc = "PNP counterpart: turns on when the base is pulled below the emitter.",
})
add({
	id = "nmos",
	name = "N-MOSFET 2N7000",
	category = "semiconductor",
	sim = "nmos",
	pins = row({ "S", "G", "D" }),
	props = { vth = 2.0, k = 0.5, ron = 1.8 },
	color = Color3.fromRGB(25, 25, 25),
	price = 3,
	tier = 2,
	desc = "Voltage-controlled switch: conducts D→S when Vgs exceeds threshold.",
})
add({
	id = "nmos_power",
	name = "Logic-Level MOSFET (TO-220)",
	category = "semiconductor",
	sim = "nmos",
	pins = row({ "G", "D", "S" }),
	props = { vth = 1.5, k = 8, ron = 0.03 },
	color = Color3.fromRGB(25, 25, 25),
	price = 6,
	tier = 2,
	desc = "Low-resistance power switch for motors and lamps.",
})
add({
	id = "pmos",
	name = "P-MOSFET",
	category = "semiconductor",
	sim = "pmos",
	pins = row({ "S", "G", "D" }),
	props = { vth = 2.0, k = 0.5, ron = 2.0 },
	color = Color3.fromRGB(25, 25, 25),
	price = 3,
	tier = 2,
	desc = "High-side switch: conducts S→D when the gate is pulled below the source.",
})
add({
	id = "reg_7805",
	name = "7805 Regulator 5V",
	category = "power",
	sim = "regulator",
	pins = row({ "IN", "GND", "OUT" }),
	props = { vout = 5, dropout = 2, maxCurrent = 1 },
	color = Color3.fromRGB(35, 35, 35),
	price = 4,
	tier = 2,
	desc = "Linear regulator: OUT = 5 V while IN ≥ 7 V.",
})
add({
	id = "reg_3v3",
	name = "LDO Regulator 3.3V",
	category = "power",
	sim = "regulator",
	pins = row({ "IN", "GND", "OUT" }),
	props = { vout = 3.3, dropout = 1.1, maxCurrent = 0.8 },
	color = Color3.fromRGB(35, 35, 35),
	price = 4,
	tier = 2,
	desc = "Low-dropout regulator for 3.3 V logic.",
})
add({
	id = "opamp_358",
	name = "LM358 Dual Op-Amp",
	category = "ic",
	sim = "opamp2",
	straddle = true,
	pins = dip({ "OUT1", "IN1-", "IN1+", "GND", "IN2+", "IN2-", "OUT2", "VCC" }),
	props = { gain = 100000 },
	color = Color3.fromRGB(28, 28, 32),
	price = 5,
	tier = 2,
	desc = "Two op-amps (simplified: high-gain VCVS clamped to the rails, no slew/bandwidth limits).",
})
add({
	id = "comparator_393",
	name = "LM393 Dual Comparator",
	category = "ic",
	sim = "comparator2",
	straddle = true,
	pins = dip({ "OUT1", "IN1-", "IN1+", "GND", "IN2+", "IN2-", "OUT2", "VCC" }),
	props = {},
	color = Color3.fromRGB(28, 28, 32),
	price = 4,
	tier = 2,
	desc = "Open-collector comparators: output pulls low when IN- > IN+. Needs a pull-up.",
})
add({
	id = "timer_555",
	name = "555 Timer",
	category = "ic",
	sim = "timer555",
	straddle = true,
	pins = dip({ "GND", "TRIG", "OUT", "RESET", "CTRL", "THR", "DIS", "VCC" }),
	props = {},
	color = Color3.fromRGB(28, 28, 32),
	price = 4,
	tier = 2,
	desc = "Classic timer. Wire it astable with two resistors and a capacitor to blink an LED.",
})
add({
	id = "relay",
	name = "5V Relay",
	category = "output",
	sim = "relay",
	pins = row({ "C1", "C2", "COM", "NO", "NC" }),
	props = { coilResistance = 70, pullIn = 0.04 },
	color = Color3.fromRGB(30, 80, 160),
	price = 5,
	tier = 2,
	desc = "Electromagnetic switch. Coil (C1-C2) above ~40 mA pulls COM from NC to NO. Add a flyback diode!",
})
add({
	id = "ldr",
	name = "Light Sensor (LDR)",
	category = "sensor",
	sim = "ldr",
	pins = two("1", "2", 1),
	props = { light = 0.5 },
	envInput = "light",
	color = Color3.fromRGB(200, 120, 80),
	price = 2,
	tier = 2,
	desc = "Photoresistor: ~1 MΩ dark, ~1 kΩ bright. Use it in a voltage divider.",
})
add({
	id = "thermistor",
	name = "NTC Thermistor 10k",
	category = "sensor",
	sim = "thermistor",
	pins = two("1", "2", 1),
	props = { temperature = 25, r25 = 10000, beta = 3950 },
	envInput = "temperature",
	color = Color3.fromRGB(40, 40, 40),
	price = 2,
	tier = 2,
	desc = "Resistance drops as temperature rises (B = 3950).",
})
add({
	id = "tmp36",
	name = "Analog Temp Sensor (TMP36-style)",
	category = "sensor",
	sim = "tempsensor",
	pins = row({ "VS", "VOUT", "GND" }),
	props = { temperature = 25 },
	envInput = "temperature",
	color = Color3.fromRGB(30, 30, 30),
	price = 3,
	tier = 2,
	desc = "VOUT = 0.5 V + 10 mV/°C (needs a 2.7–5.5 V supply).",
})
add({
	id = "motor",
	name = "DC Motor",
	category = "output",
	sim = "load",
	loadKind = "motor",
	pins = two("+", "-", 2),
	props = { resistance = 12, threshold = 0.05 },
	color = Color3.fromRGB(180, 180, 190),
	price = 5,
	tier = 2,
	desc = "Speed follows voltage (simplified: no back-EMF). Drive it through a transistor, not a GPIO pin.",
})

----------------------------------------------------------------- Tier 3: embedded peripherals
add({
	id = "hall",
	name = "Hall Effect Sensor",
	category = "sensor",
	sim = "digitalsensor",
	pins = row({ "VCC", "GND", "OUT" }),
	props = { magnet = false },
	envInput = "magnet",
	activeLow = true,
	color = Color3.fromRGB(30, 30, 30),
	price = 3,
	tier = 3,
	desc = "Digital magnetic sensor; OUT pulls low near a magnet.",
})
add({
	id = "pir",
	name = "PIR Motion Sensor",
	category = "sensor",
	sim = "digitalsensor",
	pins = row({ "VCC", "OUT", "GND" }),
	props = { motion = false },
	envInput = "motion",
	color = Color3.fromRGB(240, 240, 240),
	price = 5,
	tier = 3,
	desc = "OUT goes high when motion is detected.",
})
add({
	id = "ultrasonic",
	name = "Ultrasonic Distance Sensor",
	category = "sensor",
	sim = "ultrasonic",
	pins = row({ "VCC", "TRIG", "ECHO", "GND" }),
	props = { distance = 50 },
	envInput = "distance",
	color = Color3.fromRGB(30, 100, 200),
	price = 6,
	tier = 3,
	desc = "Pulse TRIG, time the ECHO pulse with pulseIn(): cm = µs × 0.0343 / 2.",
})
add({
	id = "ir_distance",
	name = "IR Distance Sensor (analog)",
	category = "sensor",
	sim = "irdistance",
	pins = row({ "VOUT", "GND", "VCC" }),
	props = { distance = 30 },
	envInput = "distance",
	color = Color3.fromRGB(40, 40, 50),
	price = 6,
	tier = 3,
	desc = "Output voltage roughly inversely proportional to distance (10–80 cm).",
})
add({
	id = "imu",
	name = "6-Axis IMU (I²C)",
	category = "sensor",
	sim = "busdevice",
	bus = "imu",
	pins = row({ "VCC", "GND", "SCL", "SDA" }),
	props = { ax = 0, ay = 0, az = 1, gx = 0, gy = 0, gz = 0 },
	envInput = "motion6",
	color = Color3.fromRGB(20, 80, 160),
	price = 8,
	tier = 3,
	desc = "Accelerometer + gyroscope on the I²C bus: imu.ax(), imu.gz() ...",
})
add({
	id = "env_sensor",
	name = "Environment Sensor (I²C)",
	category = "sensor",
	sim = "busdevice",
	bus = "env",
	pins = row({ "VCC", "GND", "SCL", "SDA" }),
	props = { temperature = 22, humidity = 45, pressure = 1013 },
	envInput = "climate",
	color = Color3.fromRGB(120, 40, 140),
	price = 8,
	tier = 3,
	desc = "Temperature, humidity and pressure on the I²C bus: env.temperature() ...",
})
add({
	id = "servo",
	name = "Micro Servo",
	category = "output",
	sim = "servo",
	pins = row({ "GND", "V+", "SIG" }),
	props = {},
	color = Color3.fromRGB(40, 90, 200),
	price = 6,
	tier = 3,
	desc = "Angle 0–180° set by servoWrite(pin, angle) on the GPIO wired to SIG.",
})
add({
	id = "stepper",
	name = "Stepper Motor + Driver",
	category = "output",
	sim = "stepper",
	pins = row({ "IN1", "IN2", "IN3", "IN4", "VCC", "GND" }),
	props = {},
	color = Color3.fromRGB(30, 110, 60),
	price = 9,
	tier = 3,
	desc = "Energise IN1..IN4 in sequence to step (full-step: 2048 steps/rev).",
})
add({
	id = "seven_seg",
	name = "7-Segment Display (CC)",
	category = "output",
	sim = "sevenseg",
	straddle = true,
	pins = {
		{ name = "E", dx = 0, dy = 1 },
		{ name = "D", dx = 1, dy = 1 },
		{ name = "COM", dx = 2, dy = 1 },
		{ name = "C", dx = 3, dy = 1 },
		{ name = "DP", dx = 4, dy = 1 },
		{ name = "B", dx = 4, dy = 0 },
		{ name = "A", dx = 3, dy = 0 },
		{ name = "COM2", dx = 2, dy = 0 },
		{ name = "F", dx = 1, dy = 0 },
		{ name = "G", dx = 0, dy = 0 },
	},
	props = { vf = 2.0, rs = 15 },
	color = Color3.fromRGB(20, 20, 20),
	price = 4,
	tier = 3,
	desc = "Eight LEDs (a–g, dp) with a common cathode. Each segment needs a resistor.",
})
add({
	id = "lcd1602",
	name = "16×2 LCD (I²C)",
	category = "output",
	sim = "busdevice",
	bus = "lcd",
	pins = row({ "GND", "VCC", "SDA", "SCL" }),
	props = {},
	color = Color3.fromRGB(40, 120, 60),
	price = 8,
	tier = 3,
	desc = 'Character display: lcd.setCursor(c, r); lcd.print("hi");',
})
add({
	id = "oled",
	name = "128×64 OLED (I²C)",
	category = "output",
	sim = "busdevice",
	bus = "oled",
	pins = row({ "GND", "VCC", "SCL", "SDA" }),
	props = {},
	color = Color3.fromRGB(20, 20, 30),
	price = 10,
	tier = 3,
	desc = 'Pixel display: oled.clear(); oled.text(x, y, "T=" + t); oled.pixel(x, y); oled.show();',
})

----------------------------------------------------------------- Tier 5: logic ICs
local quadPins = { "1A", "1B", "1Y", "2A", "2B", "2Y", "GND", "3Y", "3A", "3B", "4Y", "4A", "4B", "VCC" }
local quadGates = { { "1A", "1B", "1Y" }, { "2A", "2B", "2Y" }, { "3A", "3B", "3Y" }, { "4A", "4B", "4Y" } }
for _, g in ipairs({
	{ "ic_7408", "74HC08 Quad AND", "AND" },
	{ "ic_7432", "74HC32 Quad OR", "OR" },
	{ "ic_7486", "74HC86 Quad XOR", "XOR" },
	{ "ic_7400", "74HC00 Quad NAND", "NAND" },
}) do
	local gates = {}
	for _, q in ipairs(quadGates) do
		table.insert(gates, { op = g[3], ins = { q[1], q[2] }, out = q[3] })
	end
	add({
		id = g[1],
		name = g[2],
		category = "ic",
		sim = "logicic",
		straddle = true,
		pins = dip(quadPins),
		gates = gates,
		color = Color3.fromRGB(28, 28, 32),
		price = 3,
		tier = 5,
		desc = g[2] .. ": four 2-input gates. Pin 7 = GND, pin 14 = VCC (2–6 V).",
	})
end
add({
	id = "ic_7402",
	name = "74HC02 Quad NOR",
	category = "ic",
	sim = "logicic",
	straddle = true,
	pins = dip({ "1Y", "1A", "1B", "2Y", "2A", "2B", "GND", "3A", "3B", "3Y", "4A", "4B", "4Y", "VCC" }),
	gates = {
		{ op = "NOR", ins = { "1A", "1B" }, out = "1Y" },
		{ op = "NOR", ins = { "2A", "2B" }, out = "2Y" },
		{ op = "NOR", ins = { "3A", "3B" }, out = "3Y" },
		{ op = "NOR", ins = { "4A", "4B" }, out = "4Y" },
	},
	color = Color3.fromRGB(28, 28, 32),
	price = 3,
	tier = 5,
	desc = "Four 2-input NOR gates.",
})
do
	local inv = {}
	for i = 1, 6 do
		table.insert(inv, { op = "NOT", ins = { i .. "A" }, out = i .. "Y" })
	end
	add({
		id = "ic_7404",
		name = "74HC04 Hex Inverter",
		category = "ic",
		sim = "logicic",
		straddle = true,
		pins = dip({ "1A", "1Y", "2A", "2Y", "3A", "3Y", "GND", "4Y", "4A", "5Y", "5A", "6Y", "6A", "VCC" }),
		gates = inv,
		color = Color3.fromRGB(28, 28, 32),
		price = 3,
		tier = 5,
		desc = "Six NOT gates.",
	})
end
add({
	id = "ic_7474",
	name = "74HC74 Dual D Flip-Flop",
	category = "ic",
	sim = "logicic",
	straddle = true,
	pins = dip({ "1CLR", "1D", "1CLK", "1PRE", "1Q", "1QN", "GND", "2QN", "2Q", "2PRE", "2CLK", "2D", "2CLR", "VCC" }),
	flops = {
		{ d = "1D", clk = "1CLK", q = "1Q", qn = "1QN", clr = "1CLR", pre = "1PRE" },
		{ d = "2D", clk = "2CLK", q = "2Q", qn = "2QN", clr = "2CLR", pre = "2PRE" },
	},
	color = Color3.fromRGB(28, 28, 32),
	price = 4,
	tier = 5,
	desc = "Two edge-triggered D flip-flops with active-low preset/clear.",
})
add({
	id = "ic_74161",
	name = "74HC161 4-bit Counter",
	category = "ic",
	sim = "logicic",
	straddle = true,
	pins = dip({ "CLR", "CLK", "A", "B", "C", "D", "ENP", "GND", "LOAD", "ENT", "QD", "QC", "QB", "QA", "RCO", "VCC" }),
	counter = true,
	color = Color3.fromRGB(28, 28, 32),
	price = 5,
	tier = 5,
	desc = "Synchronous binary counter with active-low clear and load.",
})

----------------------------------------------------------------- computing boards (offboard)
local unoPins = {}
for i = 0, 13 do
	table.insert(unoPins, { name = "D" .. i, gpio = i })
end
for i = 0, 5 do
	table.insert(unoPins, { name = "A" .. i, gpio = 14 + i, analog = i })
end
for _, n in ipairs({ "5V", "3V3", "GND", "VIN" }) do
	table.insert(unoPins, { name = n })
end
add({
	id = "board_uno",
	name = "Volta Uno (Arduino-style)",
	category = "computing",
	sim = "mcu",
	offboard = true,
	pins = unoPins,
	props = {},
	mcu = { pwm = { 3, 5, 6, 9, 10, 11 }, adcBits = 10, sda = "A4", scl = "A5", led = 13, logicV = 5 },
	interfaces = { "CLite", "Serial", "I2C", "PWM" },
	color = Color3.fromRGB(0, 120, 140),
	price = 25,
	tier = 3,
	desc = "5 V microcontroller board: 14 digital pins (6 PWM), 6 analog inputs (10-bit), on-board LED on D13.",
})
local s3Pins = {}
for _, i in ipairs({ 0, 2, 4, 5, 12, 13, 14, 15, 16, 17, 18, 19, 21, 22, 23, 25, 26, 27, 32, 33, 34, 35 }) do
	table.insert(s3Pins, { name = "IO" .. i, gpio = i, analog = (i >= 32) and (i - 32) or nil })
end
for _, n in ipairs({ "3V3", "GND", "5V" }) do
	table.insert(s3Pins, { name = n })
end
add({
	id = "board_s3",
	name = "Volta S3 (ESP32-style)",
	category = "computing",
	sim = "mcu",
	offboard = true,
	pins = s3Pins,
	props = {},
	mcu = { pwmAll = true, adcBits = 12, sda = "IO21", scl = "IO22", led = 2, logicV = 3.3, wifi = true },
	interfaces = { "CLite", "Serial", "I2C", "PWM", "WiFi (simulated)" },
	color = Color3.fromRGB(20, 20, 26),
	price = 40,
	tier = 3,
	desc = "3.3 V board with 12-bit ADC, PWM on every pin and simulated Wi-Fi messaging.",
})
local piPins = {}
for i = 2, 27 do
	table.insert(piPins, { name = "GPIO" .. i, gpio = i })
end
for _, n in ipairs({ "3V3", "5V", "GND" }) do
	table.insert(piPins, { name = n })
end
add({
	id = "board_pi",
	name = "Volta Pi (single-board computer)",
	category = "computing",
	sim = "mcu",
	offboard = true,
	pins = piPins,
	props = {},
	mcu = { pwmAll = true, adcBits = 0, sda = "GPIO2", scl = "GPIO3", logicV = 3.3, computer = true },
	interfaces = { "PyLite", "Shell", "GPIO", "I2C" },
	color = Color3.fromRGB(30, 130, 60),
	price = 60,
	tier = 4,
	desc = "Raspberry Pi-inspired computer with a simulated terminal, virtual filesystem and PyLite. No analog inputs.",
})
local fpgaPins = {}
for i = 0, 15 do
	table.insert(fpgaPins, { name = "IO" .. i, gpio = i })
end
for _, n in ipairs({ "3V3", "GND" }) do
	table.insert(fpgaPins, { name = n })
end
add({
	id = "board_fpga",
	name = "Volta FPGA-1",
	category = "computing",
	sim = "mcu",
	offboard = true,
	pins = fpgaPins,
	props = {},
	mcu = { logicV = 3.3, fpga = true },
	interfaces = { "VeriLite HDL" },
	color = Color3.fromRGB(110, 40, 160),
	price = 90,
	tier = 6,
	desc = "FPGA dev board: 16 user I/O, 8 LEDs, 8 switches, 4 buttons, 4-digit 7-seg (simulated fabric).",
})

----------------------------------------------------------------- API
function Registry.Get(id: string)
	return Registry.Defs[id]
end

function Registry.PinIndex(def, pinName: string): number?
	for i, p in ipairs(def.pins) do
		if p.name == pinName then return i end
	end
	return nil
end

function Registry.ByCategory(cat: string)
	local out = {}
	for _, id in ipairs(Registry.Order) do
		if Registry.Defs[id].category == cat then table.insert(out, Registry.Defs[id]) end
	end
	return out
end

-- Human-friendly SI formatting used by the editor, instruments and shop.
function Registry.FormatValue(v: number, unit: string): string
	local a = math.abs(v)
	local prefixes = { { 1e9, "G" }, { 1e6, "M" }, { 1e3, "k" }, { 1, "" }, { 1e-3, "m" }, { 1e-6, "µ" }, { 1e-9, "n" }, { 1e-12, "p" } }
	if a < 1e-15 then return "0 " .. unit end
	for _, p in ipairs(prefixes) do
		if a >= p[1] * 0.9999 then return string.format("%.3g", v / p[1]) .. " " .. p[2] .. unit end
	end
	return string.format("%.3g %s", v, unit)
end

function Registry.Summary(def, props): string
	props = props or def.props
	if def.sim == "resistor" then return Registry.FormatValue(props.resistance, "Ω") end
	if def.sim == "capacitor" then return Registry.FormatValue(props.capacitance, "F") end
	if def.sim == "inductor" then return Registry.FormatValue(props.inductance, "H") end
	if def.sim == "pot" then return Registry.FormatValue(props.resistance, "Ω") .. " @" .. math.floor(props.position * 100) .. "%" end
	if def.sim == "fuse" then return Registry.FormatValue(props.rating, "A") end
	if def.sim == "battery" then return Registry.FormatValue(props.voltage, "V") end
	return ""
end

return Registry
