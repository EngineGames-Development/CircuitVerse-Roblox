-- Puzzle rooms: every preset loads and starts unsolved, a reference solution earns 3 stars, and the bench
-- rules keep the bolted-down preset and the part supply intact.
return function(OW)
	local Model = require(OW.Simulation.CircuitModel)
	local Puzzles = require(OW.Content.Puzzles)
	local services = game:GetService("ServerScriptService").CircuitVerseServer.Services:Clone()
	local Bench = require(services.BenchService)
	local PS = require(services.PuzzleService)
	PS.Init({ Bench = Bench })

	-- reference solutions: parts { type, x, y, rot } and wires { a, b }; `cut` removes the loose preset wire
	local SOLUTIONS = {
		pz_spark = { parts = { { "resistor", 5, 3 } }, wires = { { "2,1", "5,2" }, { "9,2", "3,0" } } },
		pz_too_bright = { cut = true, parts = { { "resistor", 5, 3 } }, wires = {} },
		pz_doorbell = { parts = { { "button", 3, 6 } }, wires = { { "2,1", "3,2" } } },
		pz_series_pair = {
			parts = { { "resistor", 5, 3 }, { "led_red", 8, 4 }, { "led_red", 9, 5 } },
			wires = { { "2,1", "5,2" }, { "10,2", "3,0" } },
		},
		pz_two_lights = {
			parts = { { "resistor", 5, 3 }, { "resistor", 5, 4 }, { "led_green", 8, 5 }, { "led_green", 8, 6 } },
			wires = { { "2,1", "5,2" }, { "9,2", "3,0" } },
		},
		pz_pick_colour = { parts = { { "switch_slide", 5, 4 } }, wires = { { "2,1", "6,2" }, { "5,2", "12,2" }, { "7,2", "20,2" } } },
		pz_analog_switch = { parts = { { "npn", 10, 4 }, { "resistor", 11, 3 }, { "button", 14, 6 } }, wires = { { "16,1", "16,2" } } },
		pz_night_light = {
			parts = { { "resistor", 11, 3, 0, { resistance = 47000 } }, { "ldr", 11, 6, 1 } },
			wires = { { "11,8", "6,0" } },
		},
		pz_blink = {
			parts = {},
			wires = {},
			code = "void setup() {\n  pinMode(13, OUTPUT);\n}\n\nvoid loop() {\n  digitalWrite(13, HIGH);\n  delay(500);\n  digitalWrite(13, LOW);\n  delay(500);\n}\n",
		},
	}

	local function bench()
		return { id = "test", circuit = Model.New(), code = {}, graph = nil, piFiles = nil }
	end

	local function solve(b, sol)
		if sol.cut then
			for id in pairs(b.circuit.wires) do
				if not b.puzzle.locked[id] then b.circuit.wires[id] = nil end
			end
		end
		for _, e in ipairs(sol.parts) do
			Bench.PuzzleGuard(b, "place", { type = e[1] })
			local comp = Model.AddComponent(b.circuit, e[1], e[2], e[3], e[4] or 0)
			assert(comp, e[1] .. " fits")
			for k, v in pairs(e[5] or {}) do
				assert(Model.SetProp(b.circuit, comp, k, v), k)
			end
		end
		for _, e in ipairs(sol.wires) do
			assert(Model.AddWire(b.circuit, e[1], e[2], 1), e[1] .. "→" .. e[2])
		end
		if sol.code then b.code.clite = sol.code end
	end

	local function fails(fn)
		local ok, err = pcall(fn)
		return not ok and typeof(err) == "table" and err.userError == true
	end

	return {
		["every puzzle has a reference solution worth 3 stars"] = function(t)
			for _, p in ipairs(Puzzles.List) do
				local sol = SOLUTIONS[p.id]
				t.ok(sol ~= nil, p.id .. " has a reference solution in this spec")
				local b = bench()
				PS.Load(b, p)
				local passed = PS.Evaluate(b, p)
				t.ok(not passed, p.id .. " must not be solved at the start")
				solve(b, sol)
				local ok, results, pieces, stars = PS.Evaluate(b, p)
				local why = {}
				for _, r in ipairs(results) do
					if not r.ok then table.insert(why, r.text) end
				end
				t.ok(ok, p.id .. " solved: " .. table.concat(why, " | "))
				t.eq(stars, 3, p.id .. " stars with " .. pieces .. " pieces")
			end
		end,
		["night light needs a big base resistor"] = function(t)
			local b = bench()
			PS.Load(b, Puzzles.ById.pz_night_light)
			Model.AddComponent(b.circuit, "resistor", 11, 3, 0) -- default 220 Ω: the LED never turns off
			Model.AddComponent(b.circuit, "ldr", 11, 6, 1)
			Model.AddWire(b.circuit, "11,8", "6,0", 1)
			t.ok(not PS.Evaluate(b, Puzzles.ById.pz_night_light), "220 Ω base resistor must not pass")
		end,
		["taster puzzles belong to their labs"] = function(t)
			t.eq(Puzzles.ById.pz_blink.lab, "Embedded Systems Lab")
			t.eq(Puzzles.ById.pz_analog_switch.lab, "Analog Electronics Lab")
			t.eq(Puzzles.ById.pz_spark.lab, "Puzzle Arcade")
			local b = bench()
			PS.Load(b, Puzzles.ById.pz_blink)
			t.ok(string.find(b.code.clite, "HIGH", 1, true) ~= nil, "blink puzzle loads its starter code")
		end,
		["star thresholds"] = function(t)
			local p = Puzzles.ById.pz_spark
			t.eq(Puzzles.Stars(p, 3), 3)
			t.eq(Puzzles.Stars(p, 4), 2)
			t.eq(Puzzles.Stars(p, 5), 2)
			t.eq(Puzzles.Stars(p, 9), 1)
		end,
		["doorbell needs the button, not a jumper"] = function(t)
			local b = bench()
			PS.Load(b, Puzzles.ById.pz_doorbell)
			Model.AddWire(b.circuit, "2,1", "5,2", 1) -- straight to the resistor: always on
			t.ok(not PS.Evaluate(b, Puzzles.ById.pz_doorbell), "a wire instead of the button must not pass")
		end,
		["bench rules protect the preset and the part supply"] = function(t)
			local b = bench()
			PS.Load(b, Puzzles.ById.pz_doorbell)
			local lockedComp, lockedWire
			for id in pairs(b.circuit.comps) do
				lockedComp = id
			end
			for id in pairs(b.circuit.wires) do
				lockedWire = id
			end
			t.ok(b.puzzle.locked[lockedComp] and b.puzzle.locked[lockedWire], "preset is bolted down")
			t.ok(
				fails(function()
					Bench.PuzzleGuard(b, "place", { type = "led_red" })
				end),
				"parts outside the puzzle are refused"
			)
			t.ok(
				fails(function()
					Bench.PuzzleGuard(b, "remove", { id = lockedComp })
				end),
				"bolted parts can't be removed"
			)
			t.ok(
				fails(function()
					Bench.PuzzleGuard(b, "move", { id = lockedComp })
				end),
				"bolted parts can't be moved"
			)
			t.ok(
				fails(function()
					Bench.PuzzleGuard(b, "unwire", { id = lockedWire })
				end),
				"bolted wires can't be removed"
			)
			t.ok(
				fails(function()
					Bench.PuzzleGuard(b, "prop", { id = lockedComp, key = "resistance" })
				end),
				"bolted parts keep their values"
			)
			t.ok(
				fails(function()
					Bench.PuzzleGuard(b, "bench", { settings = { psuVoltage = 30 } })
				end),
				"the supply is fixed"
			)
			Bench.PuzzleGuard(b, "place", { type = "button" })
			Model.AddComponent(b.circuit, "button", 3, 6, 0)
			t.ok(
				fails(function()
					Bench.PuzzleGuard(b, "place", { type = "button" })
				end),
				"only one button in this puzzle"
			)
			t.eq(Bench.PuzzlePieces(b), 1, "pieces count only the player's additions")
		end,
	}
end
