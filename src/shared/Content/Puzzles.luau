-- CircuitVerse puzzle rooms: short breadboard puzzles with a few parts and one goal.
--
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
}

Puzzles.List = list
Puzzles.ById = {}
for i, p in ipairs(list) do
	p.index = i
	p.xp = p.xp or 25
	p.coins = p.coins or 15
	p.starXp = p.starXp or 10
	-- every preset has the bench supply wired to the rails
	local wires = {}
	for _, w in ipairs(RAILS) do
		table.insert(wires, { w[1], w[2], w[3] })
	end
	for _, w in ipairs(p.preset.wires) do
		table.insert(wires, w)
	end
	p.preset.wires = wires
	Puzzles.ById[p.id] = p
end

-- 1..3 stars for a solved puzzle built with `pieces` added parts + wires
function Puzzles.Stars(p, pieces: number): number
	if pieces <= p.stars[1] then return 3 end
	if pieces <= p.stars[2] then return 2 end
	return 1
end

-- client-safe summary (no checks)
function Puzzles.Public(p)
	return { id = p.id, title = p.title, goal = p.goal, hint = p.hint, parts = p.parts, stars = p.stars, xp = p.xp, coins = p.coins }
end

return Puzzles
