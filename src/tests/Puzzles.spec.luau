-- Puzzle rooms: every preset loads and starts unsolved, a reference solution earns 3 stars, and the bench
-- rules keep the bolted-down preset and the part supply intact.
return function(OW)
	local Model = require(OW.Simulation.CircuitModel)
	-- the services clone requires the live ReplicatedStorage modules, so the station models come from there too
	local Live = game:GetService("ReplicatedStorage").CircuitVerse
	local Graph = require(Live.Simulation.LogicGraph)
	local Solder = require(Live.Simulation.SolderModel)
	local Pcb = require(Live.Simulation.PcbModel)
	local Puzzles = require(OW.Content.Puzzles)
	local services = game:GetService("ServerScriptService").CircuitVerseServer.Services:Clone()
	local Bench = require(services.BenchService)
	local PS = require(services.PuzzleService)
	PS.Init({ Bench = Bench, PuzzleContent = Puzzles })

	-- reference solutions: parts { type, x, y, rot } and wires { a, b }; `cut` removes the loose preset wire
	local SOLUTIONS
	SOLUTIONS = {
		pz_solder_first = {
			fn = function(b)
				local sess = b.solder
				for id in pairs(sess.parts) do
					Solder.Place(sess, id, 0)
				end
				for _, jid in ipairs(sess.order) do
					assert(Solder.Solder(sess, jid, 1.6, 1.25))
				end
				Solder.Test(sess)
			end,
		},
		pz_pi_faster = {
			fn = function(b)
				b.code.pylite =
					"import gpio, time\ngpio.setup(17, gpio.OUT)\nfor i in range(20):\n    gpio.output(17, 1)\n    time.sleep(0.25)\n    gpio.output(17, 0)\n    time.sleep(0.25)\n"
			end,
		},
		pz_nand_xor = {
			fn = function(b)
				local g = Graph.Deserialize(b.graph)
				local ids = {}
				for id, n in pairs(g.nodes) do
					ids[n.label] = id
				end
				local n1 = Graph.AddNode(g, "NAND", 200, 140).id
				local n2 = Graph.AddNode(g, "NAND", 330, 60).id
				local n3 = Graph.AddNode(g, "NAND", 330, 220).id
				local n4 = Graph.AddNode(g, "NAND", 450, 140).id
				for _, e in ipairs({
					{ ids.a, n1, "a" },
					{ ids.b, n1, "b" },
					{ ids.a, n2, "a" },
					{ n1, n2, "b" },
					{ ids.b, n3, "a" },
					{ n1, n3, "b" },
					{ n2, n4, "a" },
					{ n3, n4, "b" },
				}) do
					assert(Graph.Connect(g, e[1], "y", e[2], e[3]))
				end
				assert(Graph.Connect(g, n4, "y", ids.y, "a"))
				local data = Graph.Serialize(g)
				Bench.PuzzleGuard(b, "graph", { data = data })
				b.graph = data
			end,
		},
		pz_fpga_invert = {
			fn = function(b)
				b.code.verilite = "module top(input clk, input [7:0] sw, output [7:0] led);\n  assign led = ~sw;\nendmodule\n"
			end,
		},
		pz_two_keys = {
			parts = { { "button", 3, 6 }, { "button", 7, 6 } },
			wires = { { "2,1", "3,2" }, { "5,3", "7,3" }, { "9,3", "12,2" } },
		},
		pz_either_door = {
			parts = { { "button", 3, 6 }, { "button", 8, 6 } },
			wires = { { "2,1", "3,2" }, { "4,1", "8,2" }, { "5,3", "12,2" }, { "10,3", "5,4" } },
		},
		pz_dimmer = { parts = { { "potentiometer", 5, 4 }, { "resistor", 6, 3 } }, wires = { { "2,1", "5,2" } } },
		pz_half_way = { parts = { { "resistor", 5, 3 }, { "resistor", 8, 4 } }, wires = { { "2,1", "5,2" }, { "11,2", "3,0" } } },
		pz_slow_charge = {
			parts = { { "resistor", 5, 3, 0, { resistance = 1000000 } }, { "capacitor_ceramic", 8, 4, 0, { capacitance = 1e-6 } } },
			wires = { { "2,1", "5,2" }, { "9,2", "3,0" } },
		},
		pz_button_code = {
			fn = function(b)
				b.code.clite =
					"void setup() {\n  pinMode(2, INPUT_PULLUP);\n  pinMode(13, OUTPUT);\n}\n\nvoid loop() {\n  if (digitalRead(2) == LOW) {\n    digitalWrite(13, HIGH);\n  } else {\n    digitalWrite(13, LOW);\n  }\n}\n"
			end,
		},
		pz_nand_and = {
			fn = function(b)
				local g = Graph.Deserialize(b.graph)
				local ids = {}
				for id, n in pairs(g.nodes) do
					ids[n.label] = id
				end
				local n1 = Graph.AddNode(g, "NAND", 200, 140).id
				local n2 = Graph.AddNode(g, "NAND", 360, 140).id
				assert(Graph.Connect(g, ids.a, "y", n1, "a"))
				assert(Graph.Connect(g, ids.b, "y", n1, "b"))
				assert(Graph.Connect(g, n1, "y", n2, "a"))
				assert(Graph.Connect(g, n1, "y", n2, "b"))
				assert(Graph.Connect(g, n2, "y", ids.y, "a"))
				local data = Graph.Serialize(g)
				Bench.PuzzleGuard(b, "graph", { data = data })
				b.graph = data
			end,
		},
		pz_majority = {
			fn = function(b)
				local g = Graph.Deserialize(b.graph)
				local ids = {}
				for id, n in pairs(g.nodes) do
					ids[n.label] = id
				end
				local and1 = Graph.AddNode(g, "AND", 200, 60).id
				local or1 = Graph.AddNode(g, "OR", 200, 200).id
				local and2 = Graph.AddNode(g, "AND", 340, 240).id
				local or2 = Graph.AddNode(g, "OR", 470, 160).id
				for _, e in ipairs({
					{ ids.a, and1, "a" },
					{ ids.b, and1, "b" },
					{ ids.a, or1, "a" },
					{ ids.b, or1, "b" },
					{ ids.c, and2, "a" },
					{ or1, and2, "b" },
					{ and1, or2, "a" },
					{ and2, or2, "b" },
				}) do
					assert(Graph.Connect(g, e[1], "y", e[2], e[3]))
				end
				assert(Graph.Connect(g, or2, "y", ids.y, "a"))
				local data = Graph.Serialize(g)
				Bench.PuzzleGuard(b, "graph", { data = data })
				b.graph = data
			end,
		},
		pz_fpga_swap = {
			fn = function(b)
				b.code.verilite = "module top(input clk, input [7:0] sw, output [7:0] led);\n  assign led = {sw[3:0], sw[7:4]};\nendmodule\n"
			end,
		},
		pz_solder_repair = {
			fn = function(b)
				local sess = b.solder
				for id, part in pairs(sess.parts) do
					if not part.placed then Solder.Place(sess, id, 0) end
				end
				Solder.Inspect(sess)
				for _, jid in ipairs(sess.order) do
					local j = sess.joints[jid]
					if j.state ~= "unfinished" and (j.defect or j.quality < 80) then Solder.Wick(sess, jid) end
					if sess.joints[jid].state == "unfinished" then assert(Solder.Solder(sess, jid, 1.6, 1.25)) end
				end
				Solder.Test(sess)
			end,
		},
		pz_night_watch = {
			fn = function(b)
				b.code.clite =
					"void setup() {\n  pinMode(13, OUTPUT);\n}\nvoid loop() {\n  if (analogRead(A0) > 512) {\n    digitalWrite(13, HIGH);\n  } else {\n    digitalWrite(13, LOW);\n  }\n}\n"
			end,
		},
		pz_pcb_route = {
			fn = function(b)
				local d = b.pcb
				Pcb.PlacePart(d, "J1", 2, 9, 0)
				Pcb.PlacePart(d, "R1", 2, 3, 0)
				Pcb.PlacePart(d, "D1", 12, 3, 0)
				Pcb.AddTrace(d, "T", 2, 3, 2, 9)
				Pcb.AddTrace(d, "T", 6, 3, 12, 3)
				Pcb.AddTrace(d, "T", 14, 3, 14, 11)
				Pcb.AddTrace(d, "T", 14, 11, 4, 11)
				Pcb.AddTrace(d, "T", 4, 11, 4, 10)
				Pcb.AddTrace(d, "T", 4, 10, 3, 9)
				-- what Ops.pcb stores after the DRC
				local a = Pcb.Analyze(d)
				b.pcbResult = { template = d.template, unrouted = a.unrouted, drcErrors = a.drcErrors, layers = d.layers, manufactured = false }
			end,
		},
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
		return { id = "test", circuit = Model.New(), code = {}, graph = Graph.Serialize(Graph.New()), piFiles = nil }
	end

	local function solve(b, sol)
		if sol.fn then
			sol.fn(b)
			return
		end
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
				t.eq(stars, 3, p.id .. " stars with score " .. pieces)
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
		["NAND Only refuses other gates, extra gates and losing its I/O"] = function(t)
			local b = bench()
			PS.Load(b, Puzzles.ById.pz_nand_xor)
			local g = Graph.Deserialize(b.graph)
			Graph.AddNode(g, "XOR", 200, 140)
			t.ok(
				fails(function()
					Bench.PuzzleGuard(b, "graph", { data = Graph.Serialize(g) })
				end),
				"an XOR block is refused"
			)
			local g2 = Graph.Deserialize(b.graph)
			for _ = 1, 7 do
				Graph.AddNode(g2, "NAND", 200, 140)
			end
			t.ok(
				fails(function()
					Bench.PuzzleGuard(b, "graph", { data = Graph.Serialize(g2) })
				end),
				"a seventh NAND is refused"
			)
			local g3 = Graph.Deserialize(b.graph)
			for id, n in pairs(g3.nodes) do
				if n.label == "y" then Graph.RemoveNode(g3, id) end
			end
			t.ok(
				fails(function()
					Bench.PuzzleGuard(b, "graph", { data = Graph.Serialize(g3) })
				end),
				"removing the output is refused"
			)
			t.ok(
				fails(function()
					Bench.PuzzleGuard(b, "solderNew", { template = "led_practice" })
				end),
				"starting another board is refused"
			)
		end,
		["quality stars for soldering"] = function(t)
			local p = Puzzles.ById.pz_solder_first
			t.eq(Puzzles.Stars(p, 95), 3)
			t.eq(Puzzles.Stars(p, 80), 2)
			t.eq(Puzzles.Stars(p, 61), 1)
			t.eq(Puzzles.Stars(Puzzles.ById.pz_fpga_invert, 0), 3, "no metric: solving is 3 stars")
		end,
		["Two-Key Lock rejects parallel buttons, Either Door rejects series"] = function(t)
			local b = bench()
			PS.Load(b, Puzzles.ById.pz_two_keys)
			solve(b, SOLUTIONS.pz_either_door)
			t.ok(not PS.Evaluate(b, Puzzles.ById.pz_two_keys), "parallel buttons must not open the two-key lock")
			local b2 = bench()
			PS.Load(b2, Puzzles.ById.pz_either_door)
			solve(b2, SOLUTIONS.pz_two_keys)
			t.ok(not PS.Evaluate(b2, Puzzles.ById.pz_either_door), "series buttons must not pass Either Door")
		end,
		["Dimmer needs the knob in the LED's path"] = function(t)
			local b = bench()
			PS.Load(b, Puzzles.ById.pz_dimmer)
			-- resistor fed straight from +, knob placed off to the side: brightness never changes
			Model.AddComponent(b.circuit, "potentiometer", 20, 4, 0)
			Model.AddComponent(b.circuit, "resistor", 6, 3, 0)
			Model.AddWire(b.circuit, "2,1", "6,2", 1)
			t.ok(not PS.Evaluate(b, Puzzles.ById.pz_dimmer), "a knob that isn't in the circuit must not pass")
		end,
		["daily challenge: same pick everywhere, every puzzle comes up"] = function(t)
			t.eq(PS.DailyId(20000), PS.DailyId(20000), "deterministic")
			local seen, n = {}, 0
			for day = 20000, 20000 + #Puzzles.List - 1 do
				local id = PS.DailyId(day)
				if not seen[id] then
					seen[id] = true
					n += 1
				end
				t.ok(Puzzles.ById[id] ~= nil, "daily id is a real puzzle")
			end
			t.eq(n, #Puzzles.List, "every puzzle is a daily once per cycle")
			t.ok(PS.DailyId(20000) ~= PS.DailyId(20001), "consecutive days differ")
		end,
		["daily challenge: once a day, streaks grow, lapse and cap"] = function(t)
			local d = { daily = { day = 0, streak = 0 } }
			local r1 = PS.ClaimDaily(d, 100)
			t.eq(r1.streak, 1)
			t.eq(r1.coins, PS.DailyCoins, "day 1 bonus")
			t.ok(PS.ClaimDaily(d, 100) == nil, "only once per day")
			local r2 = PS.ClaimDaily(d, 101)
			t.eq(r2.streak, 2)
			t.eq(r2.coins, PS.DailyCoins + PS.StreakCoins, "streak raises the bonus")
			t.eq(PS.Streak(d.daily, 102), 2, "streak still shows the next day")
			t.eq(PS.Streak(d.daily, 103), 0, "a missed day ends the streak")
			t.eq(PS.ClaimDaily(d, 104).streak, 1, "and it starts again")
			for day = 105, 120 do
				PS.ClaimDaily(d, day)
			end
			local capped = PS.ClaimDaily(d, 121)
			t.eq(capped.coins, PS.DailyCoins + (PS.StreakCap - 1) * PS.StreakCoins, "bonus caps at a 7-day streak")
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
