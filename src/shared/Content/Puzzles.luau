-- CircuitVerse puzzle rooms: short breadboard puzzles with a few parts and one goal.
--
-- Puzzles are played at a station (`station`: breadboard by default, or embedded, pi, logic, fpga, solder, pcb)
-- and rated by a `metric`: "pieces" (parts + wires added, fewer is better), "gates" (logic blocks added),
-- "quality" (soldered board quality, higher is better) or "none" (solving it is worth 3 stars).
-- Puzzles belong to a lab (default the Puzzle Arcade on the plaza); the taster puzzles let anyone try a lab's
-- stations before they have its rank (rewards are the same for everyone).
-- Each puzzle starts from a preset board. Preset parts and wires are bolted down (the player can't move or remove
-- them), except those marked "loose" (last entry: part of the puzzle: e.g. a jumper that has to go). The player gets a
-- limited supply of `parts`; wires are free. The same simulation checks as missions (Content/MissionChecks) decide
-- whether it is solved, and the number of pieces the player added (parts + wires) gives 1–3 stars.
--
-- Preset layout reference (Config.Breadboard): y 0 = top − rail, 1 = top + rail, 2..6 = rows a–e (one strip per
-- column), 7..11 = rows f–j. A resistor spans 3 columns, an LED 1, a push button straddles rows e/f.
local Puzzles = {}

-- the bench supply and its rails are wired in every puzzle
local RAILS = { { "PSU:+", "1,1", 1 }, { "PSU:-", "1,0", 2 } }

local list = {
	{
		id = "pz_spark",
		title = "Spark",
		goal = "Light the LED. It needs a resistor to stay alive.",
		hint = "The LED's long leg (anode) is in column 8. Feed it from the + rail through the resistor; its other leg goes to the − rail.",
		parts = { resistor = 1 },
		preset = {
			comps = { { "led_red", 8, 4, 0 } },
			wires = {},
		},
		stars = { 3, 5 },
		checks = { { type = "ledLit", min = 1 }, { type = "noFailures" } },
	},
	{
		id = "pz_too_bright",
		title = "Too Bright!",
		goal = "This LED burns out the moment the power is on. Make it shine safely.",
		hint = "The loose jumper connects the LED straight to the supply. Take it out and put a resistor in its place.",
		parts = { resistor = 1 },
		preset = {
			comps = { { "led_red", 8, 4, 0 } },
			wires = { { "2,1", "5,2", 1 }, { "9,2", "3,0", 2 }, { "5,5", "8,5", 3, "loose" } },
		},
		stars = { 1, 2 },
		checks = { { type = "ledLit", min = 1, current = { 0.005, 0.025 } }, { type = "noFailures" } },
	},
	{
		id = "pz_doorbell",
		title = "Doorbell",
		goal = "The LED should light only while the button is held.",
		hint = "A push button straddles the centre gap. Pressing joins its left legs to its right legs. Column 5 feeds the resistor.",
		parts = { button = 1 },
		preset = {
			comps = { { "resistor", 5, 3, 0 }, { "led_red", 8, 4, 0 } },
			wires = { { "9,2", "3,0", 2 } },
		},
		stars = { 2, 4 },
		checks = {
			{ type = "uses", types = { "button" } },
			{ type = "inputControls", input = "button", prop = "pressed", a = false, b = true, text = "The LED doesn't follow the button" },
		},
	},
	{
		id = "pz_series_pair",
		title = "Series Pair",
		goal = "Light two LEDs with ONE resistor, one after the other.",
		hint = "In series, the first LED's cathode feeds the second LED's anode: they share a column.",
		parts = { resistor = 1, led_red = 2 },
		preset = { comps = {}, wires = {} },
		stars = { 5, 7 },
		checks = { { type = "seriesLeds", count = 2 }, { type = "noFailures" } },
	},
	{
		id = "pz_two_lights",
		title = "Two Lights",
		goal = "Light both LEDs at full brightness: each one gets its own resistor.",
		hint = "Two resistors can start in the same column: every hole in a column of five is connected.",
		parts = { resistor = 2, led_green = 2 },
		preset = { comps = {}, wires = {} },
		stars = { 6, 8 },
		checks = { { type = "ledLit", min = 2, current = { 0.004, 0.03 } }, { type = "noFailures" } },
	},
	{
		id = "pz_pick_colour",
		title = "Pick a Colour",
		goal = "One slide switch picks red or green. Never both, never neither.",
		hint = "The switch's middle leg (COM) goes to + and connects to one side or the other. Each side feeds one LED's resistor.",
		parts = { switch_slide = 1 },
		preset = {
			comps = {
				{ "resistor", 12, 3, 0 },
				{ "led_red", 15, 4, 0 },
				{ "resistor", 20, 3, 0 },
				{ "led_green", 23, 4, 0 },
			},
			wires = { { "16,2", "14,0", 2 }, { "24,2", "22,0", 2 } },
		},
		stars = { 4, 6 },
		checks = {
			{ type = "uses", types = { "switch_slide" } },
			{ type = "inputControls", input = "spdt", prop = "position", a = 0, b = 1, text = "Moving the switch doesn't change the light" },
			{ type = "ledLit", min = 1 },
		},
	},
	----------------------------------------------------------------- lab tasters: try a lab before its rank
	{
		id = "pz_analog_switch",
		lab = "Analog Electronics Lab",
		title = "Transistor Switch",
		goal = "A tiny button current switches a bigger LED current through the transistor.",
		hint = "NPN legs are E, B, C from left to right. C goes to the LED's column 12, E to the grounded column 10. "
			.. "The button feeds the base through a resistor.",
		parts = { npn = 1, resistor = 1, button = 1 },
		preset = {
			comps = { { "resistor", 5, 3, 0 }, { "led_red", 8, 5, 0 } },
			wires = { { "2,1", "5,2", 1 }, { "9,2", "12,2", 3 }, { "10,2", "4,0", 2 } },
		},
		stars = { 4, 6 },
		checks = {
			{ type = "uses", types = { "npn" } },
			{ type = "inputControls", input = "button", prop = "pressed", a = false, b = true, text = "The LED doesn't follow the button" },
			{ type = "noFailures" },
		},
	},
	{
		id = "pz_night_light",
		lab = "Analog Electronics Lab",
		title = "Night Light",
		goal = "The LED turns on by itself when it gets dark.",
		hint = "The light sensor pulls the transistor's base (column 11) towards ground in bright light. "
			.. "Pick a base resistor big enough that it loses: tens of kΩ.",
		parts = { resistor = 1, ldr = 1 },
		preset = {
			comps = { { "resistor", 5, 3, 0 }, { "led_red", 8, 5, 0 }, { "npn", 10, 4, 0 } },
			wires = { { "2,1", "5,2", 1 }, { "9,2", "12,2", 3 }, { "10,2", "4,0", 2 }, { "14,1", "14,2", 1 } },
		},
		stars = { 3, 4 },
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
	},
	{
		id = "pz_blink",
		lab = "Embedded Systems Lab",
		title = "Blink!",
		goal = "The board keeps the LED on. Change the code so it blinks once a second.",
		hint = "Inside loop(): digitalWrite(13, HIGH); delay(500); digitalWrite(13, LOW); delay(500);",
		parts = {},
		preset = {
			comps = { { "board_uno", 0, 0, 0 }, { "resistor", 5, 3, 0 }, { "led_red", 8, 4, 0 } },
			wires = { { "c1:D13", "5,2", 3 }, { "9,2", "3,0", 2 }, { "c1:GND", "2,0", 2 } },
		},
		code = { lang = "clite", text = "void setup() {\n  pinMode(13, OUTPUT);\n}\n\nvoid loop() {\n  digitalWrite(13, HIGH);\n}\n" },
		stars = { 0, 2 },
		checks = { { type = "oscillates", program = true, minHz = 0.8, maxHz = 1.25, seconds = 4 } },
	},
	{
		id = "pz_solder_first",
		lab = "Soldering Lab",
		station = "solder",
		metric = "quality",
		title = "First Joints",
		goal = "Solder the LED practice board and get it through the board tester.",
		hint = "Place every part, then hold the iron on each pad until the bar reaches the green band, feed a little solder "
			.. "and let go. Inspect, wick bad joints and redo them before you test.",
		parts = {},
		preset = { solder = "led_practice" },
		stars = { 90, 75 },
		checks = { { type = "solderBoard", template = "led_practice", minQuality = 60 } },
	},
	{
		id = "pz_pi_faster",
		lab = "Computer Lab",
		station = "pi",
		metric = "none",
		title = "Twice as Fast",
		goal = "blink.py blinks the LED once a second. Make it blink twice a second, then run it.",
		hint = "Open blink.py in the Files tab and halve both time.sleep() values. Then type: python blink.py",
		parts = {},
		preset = {
			comps = { { "board_pi", 0, 0, 0 }, { "resistor", 5, 3, 0 }, { "led_green", 8, 4, 0 } },
			wires = { { "c1:GPIO17", "5,2", 3 }, { "9,2", "3,0", 2 }, { "c1:GND", "2,0", 2 } },
		},
		files = {
			["/home/volta/blink.py"] = 'import gpio, time\n\ngpio.setup(17, gpio.OUT)\nfor i in range(20):\n    gpio.output(17, 1)\n    time.sleep(0.5)\n    gpio.output(17, 0)\n    time.sleep(0.5)\nprint("done")\n',
		},
		stars = { 0, 0 },
		checks = { { type = "oscillates", program = true, minHz = 1.6, maxHz = 2.6, seconds = 4 } },
	},
	{
		id = "pz_nand_xor",
		lab = "Digital Logic & CPU Lab",
		station = "logic",
		metric = "gates",
		title = "NAND Only",
		goal = "Make y = a XOR b using nothing but NAND gates.",
		hint = "Every gate can be built from NANDs. XOR takes four: n1 = NAND(a,b), then NAND(a,n1), NAND(b,n1), and a NAND of those two.",
		parts = { NAND = 6 },
		preset = { graph = { { "INPUT", "a", 40, 60 }, { "INPUT", "b", 40, 220 }, { "OUTPUT", "y", 560, 140 } } },
		stars = { 4, 5 },
		checks = {
			{
				type = "truthTable",
				inputs = { "a", "b" },
				outputs = { "y" },
				fn = function(i)
					return { y = (i.a + i.b) % 2 }
				end,
			},
		},
	},
	{
		id = "pz_fpga_invert",
		lab = "FPGA Lab",
		station = "fpga",
		metric = "none",
		title = "Upside Down",
		goal = "The LEDs copy the switches. Change one character so each LED is ON when its switch is OFF.",
		hint = "~ flips every bit: assign led = ~sw;",
		parts = {},
		preset = {},
		code = { lang = "verilite", text = "module top(input clk, input [7:0] sw, output [7:0] led);\n  assign led = sw;\nendmodule\n" },
		stars = { 0, 0 },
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
	},
	{
		id = "pz_pcb_route",
		lab = "PCB Engineering Lab",
		station = "pcb",
		metric = "none",
		title = "Route It",
		goal = "Place the indicator board's parts and route every connection on ONE copper layer, with a clean DRC.",
		hint = "Place J1, R1 and D1 apart from each other, then route: traces may not cross on one layer, so go around.",
		parts = {},
		preset = { pcb = "indicator" },
		stars = { 0, 0 },
		checks = { { type = "pcbDesign", template = "indicator", maxLayers = 1 } },
	},

	----------------------------------------------------------------- Puzzle Arcade, set 2
	{
		id = "pz_two_keys",
		title = "Two-Key Lock",
		goal = "The LED may only light while BOTH buttons are held.",
		hint = "Put the buttons one after the other (in series): current has to get through the first AND the second.",
		parts = { button = 2 },
		preset = {
			comps = { { "resistor", 12, 3, 0 }, { "led_red", 15, 4, 0 } },
			wires = { { "16,2", "10,0", 2 } },
		},
		stars = { 5, 7 },
		checks = {
			{ type = "inputLogic", input = "button", prop = "pressed", on = true, off = false, mode = "all", count = 2 },
			{ type = "noFailures" },
		},
	},
	{
		id = "pz_either_door",
		title = "Either Door",
		goal = "A doorbell with two buttons: either one rings (lights) it.",
		hint = "Put the buttons side by side (in parallel): both connect + to the resistor's column, so either one closes the loop.",
		parts = { button = 2 },
		preset = {
			comps = { { "resistor", 12, 3, 0 }, { "led_yellow", 15, 4, 0 } },
			wires = { { "16,2", "10,0", 2 } },
		},
		stars = { 6, 8 },
		checks = {
			{ type = "inputLogic", input = "button", prop = "pressed", on = true, off = false, mode = "any", count = 2 },
			{ type = "noFailures" },
		},
	},
	{
		id = "pz_dimmer",
		title = "Dimmer",
		goal = "Turning the knob should take the LED from bright to dim.",
		hint = "Feed the knob's end leg (A) from +, take the middle leg (W) to the resistor. The knob is a variable resistor.",
		parts = { potentiometer = 1, resistor = 1 },
		preset = {
			comps = { { "led_white", 9, 5, 0 } },
			wires = { { "10,2", "3,0", 2 } },
		},
		stars = { 3, 5 },
		checks = { { type = "dimmer", input = "pot", prop = "position", a = 0, b = 1, ratio = 3 }, { type = "noFailures" } },
	},
	{
		id = "pz_half_way",
		title = "Half Way",
		goal = "Make a point on the board that sits at half the supply: 2.5 V.",
		hint = "Two equal resistors in series split the voltage evenly. Measure the middle with the probe.",
		parts = { resistor = 2 },
		preset = { comps = {}, wires = {} },
		stars = { 4, 5 },
		checks = { { type = "divider", min = 2.35, max = 2.65 } },
	},
	{
		id = "pz_slow_charge",
		title = "Slow Charge",
		goal = "The capacitor should take about one second to charge (time constant 0.7–1.4 s).",
		hint = "Time constant = R × C. A 1 µF capacitor needs about 1 MΩ. Change values in the inspector.",
		parts = { resistor = 1, capacitor_ceramic = 1 },
		preset = { comps = {}, wires = {} },
		stars = { 4, 5 },
		checks = { { type = "capacitorTau", min = 0.7, max = 1.4, window = 6 } },
	},
	----------------------------------------------------------------- more lab tasters
	{
		id = "pz_button_code",
		lab = "Embedded Systems Lab",
		station = "embedded",
		metric = "none",
		title = "Press to Light",
		goal = "The button on pin 2 is wired up. Write loop() so the LED on pin 13 is on only while it is pressed.",
		hint = "With INPUT_PULLUP a pressed button reads LOW: if (digitalRead(2) == LOW) { digitalWrite(13, HIGH); } else { digitalWrite(13, LOW); }",
		parts = {},
		preset = {
			comps = { { "board_uno", 0, 0, 0 }, { "button", 3, 6, 0 }, { "resistor", 10, 3, 0 }, { "led_green", 13, 4, 0 } },
			wires = {
				{ "c1:D2", "3,3", 3 },
				{ "5,3", "4,0", 2 },
				{ "c1:D13", "10,2", 3 },
				{ "14,2", "6,0", 2 },
				{ "c1:GND", "2,0", 2 },
			},
		},
		code = {
			lang = "clite",
			text = "void setup() {\n  pinMode(2, INPUT_PULLUP);\n  pinMode(13, OUTPUT);\n}\n\nvoid loop() {\n  // light the LED while the button is pressed\n}\n",
		},
		stars = { 0, 0 },
		checks = {
			{
				type = "inputControls",
				input = "button",
				prop = "pressed",
				a = false,
				b = true,
				program = true,
				seconds = 0.6,
				text = "The LED doesn't follow the button yet",
			},
		},
	},
	{
		id = "pz_nand_and",
		lab = "Digital Logic & CPU Lab",
		station = "logic",
		metric = "gates",
		title = "AND from NAND",
		goal = "Make y = a AND b from NAND gates only.",
		hint = "NAND is AND followed by NOT. A NAND with both inputs tied together is a NOT.",
		parts = { NAND = 3 },
		preset = { graph = { { "INPUT", "a", 40, 60 }, { "INPUT", "b", 40, 220 }, { "OUTPUT", "y", 560, 140 } } },
		stars = { 2, 3 },
		checks = {
			{
				type = "truthTable",
				inputs = { "a", "b" },
				outputs = { "y" },
				fn = function(i)
					return { y = i.a * i.b }
				end,
			},
		},
	},
	{
		id = "pz_majority",
		lab = "Digital Logic & CPU Lab",
		station = "logic",
		metric = "gates",
		title = "Majority Vote",
		goal = "Three judges vote with a, b and c. y is 1 when at least two vote 1.",
		hint = "y = (a AND b) OR (c AND (a OR b)) needs only four gates.",
		parts = { AND = 3, OR = 3 },
		preset = {
			graph = { { "INPUT", "a", 40, 40 }, { "INPUT", "b", 40, 160 }, { "INPUT", "c", 40, 280 }, { "OUTPUT", "y", 600, 160 } },
		},
		stars = { 4, 5 },
		checks = {
			{
				type = "truthTable",
				inputs = { "a", "b", "c" },
				outputs = { "y" },
				fn = function(i)
					return { y = (i.a + i.b + i.c >= 2) and 1 or 0 }
				end,
			},
		},
	},
	{
		id = "pz_fpga_swap",
		lab = "FPGA Lab",
		station = "fpga",
		metric = "none",
		title = "Swap Halves",
		goal = "Show the left four switches on the right four LEDs and the right four on the left.",
		hint = "Slices and braces: assign led = {sw[3:0], sw[7:4]};",
		parts = {},
		preset = {},
		code = { lang = "verilite", text = "module top(input clk, input [7:0] sw, output [7:0] led);\n  assign led = sw;\nendmodule\n" },
		stars = { 0, 0 },
		checks = {
			{
				type = "hdlVectors",
				top = "top",
				ports = { "sw", "led" },
				vectors = {
					{ set = { sw = 0x0F }, expect = { led = 0xF0 } },
					{ set = { sw = 0x12 }, expect = { led = 0x21 } },
					{ set = { sw = 0xA5 }, expect = { led = 0x5A } },
				},
			},
		},
	},
	{
		id = "pz_solder_repair",
		lab = "Soldering Lab",
		station = "solder",
		metric = "quality",
		title = "Find the Faults",
		goal = "This alarm board came back broken. Find the bad joints, fix them and pass the test.",
		hint = "Inspect with the magnifier: grey joints are cold, a bridge joins two pads. Wick them clean, then solder again.",
		parts = {},
		preset = { solder = "repair_alarm" },
		stars = { 85, 75 },
		checks = { { type = "solderBoard", template = "repair_alarm", minQuality = 70 } },
	},
	{
		id = "pz_night_watch",
		lab = "Research Lab",
		station = "embedded",
		metric = "none",
		title = "Night Watch",
		goal = "The light sensor is wired to A0. Program the board so the LED comes on by itself when it gets dark.",
		hint = "analogRead(A0) goes UP when it gets dark. Blocks: if analog pin A0 is above 512 → turn pin 13 HIGH, otherwise LOW.",
		parts = {},
		preset = {
			comps = {
				{ "board_uno", 0, 0, 0 },
				{ "resistor", 5, 3, 0, "bolted", { resistance = 10000 } },
				{ "ldr", 8, 4, 0 },
				{ "resistor", 12, 3, 0 },
				{ "led_yellow", 15, 4, 0 },
			},
			wires = {
				{ "2,1", "5,2", 1 },
				{ "9,2", "3,0", 2 },
				{ "8,5", "c1:A0", 4 },
				{ "c1:D13", "12,2", 3 },
				{ "16,2", "10,0", 2 },
				{ "c1:GND", "2,0", 2 },
			},
		},
		code = {
			lang = "clite",
			text = "void setup() {\n  pinMode(13, OUTPUT);\n}\n\nvoid loop() {\n  // A0 reads the light sensor: high numbers mean dark\n}\n",
		},
		stars = { 0, 0 },
		checks = {
			{
				type = "inputControls",
				input = "ldr",
				prop = "light",
				a = 0.95,
				b = 0.05,
				program = true,
				seconds = 0.6,
				text = "The LED should be on in the dark (light 5%) and off in bright light (95%)",
			},
		},
	},
}

Puzzles.List = list
Puzzles.ById = {}
for i, p in ipairs(list) do
	p.index = i
	p.lab = p.lab or "Puzzle Arcade" -- benches show the puzzles of their own lab (BenchService lab title)
	p.station = p.station or "breadboard"
	p.metric = p.metric or (p.station == "logic" and "gates") or (p.station == "solder" and "quality") or "pieces"
	p.xp = p.xp or 25
	p.coins = p.coins or 15
	p.starXp = p.starXp or 10
	-- every breadboard-style preset has the bench supply wired to the rails
	if p.preset.comps then
		local wires = {}
		for _, w in ipairs(RAILS) do
			table.insert(wires, { w[1], w[2], w[3] })
		end
		for _, w in ipairs(p.preset.wires or {}) do
			table.insert(wires, w)
		end
		p.preset.wires = wires
	end
	Puzzles.ById[p.id] = p
end

-- 1..3 stars for a solved puzzle with `value` on its metric (pieces / gates: at most; quality: at least)
function Puzzles.Stars(p, value: number): number
	if p.metric == "none" then return 3 end
	if p.metric == "quality" then
		if value >= p.stars[1] then return 3 end
		if value >= p.stars[2] then return 2 end
		return 1
	end
	if value <= p.stars[1] then return 3 end
	if value <= p.stars[2] then return 2 end
	return 1
end

-- client-safe summary (no checks)
function Puzzles.Public(p)
	return {
		id = p.id,
		lab = p.lab,
		station = p.station,
		metric = p.metric,
		title = p.title,
		goal = p.goal,
		hint = p.hint,
		parts = p.parts,
		stars = p.stars,
		xp = p.xp,
		coins = p.coins,
	}
end

return Puzzles
