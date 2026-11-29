-- CircuitVerse PuzzleService: short puzzle rooms (Content/Puzzles) on the Puzzle Arcade benches.
--
-- Puzzle.Start loads a puzzle's preset onto a puzzle bench the player owns (bolted-down pieces, see
-- BenchService's puzzle rules). Puzzle.Submit simulates the bench on the server with the same checks as missions,
-- rates it 1–3 stars from the pieces the player added, keeps the best rating and rewards each new star once.
--
-- Daily challenge: one puzzle per UTC day, the same on every server (PS.DailyId). A 3-star solve of it that day pays
-- a bonus once per day; solving on consecutive days builds a streak that raises the bonus (up to 7 days).
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Puzzles = require(OW.Content.Puzzles)
local Checks = require(OW.Content.MissionChecks)
local Model = require(OW.Simulation.CircuitModel)
local Graph = require(OW.Simulation.LogicGraph)
local Solder = require(OW.Simulation.SolderModel)
local Pcb = require(OW.Simulation.PcbModel)
local FS = require(OW.Simulation.VirtualFS)
local Net = require(OW.Net.Net)
local Check = require(OW.Net.Check)
local Log = require(OW.Shared.Log)

local log = Log.new("Puzzles")
local PS = {}
local Data, Progress, Bench

function PS.Init(services)
	Data, Progress, Bench = services.Data, services.Progression, services.Bench
	-- tests pass a freshly loaded content module (Studio caches the live one between runs)
	if services.PuzzleContent then Puzzles = services.PuzzleContent end
end

-- Put a puzzle's starting state on a bench record (circuit, code, Pi files, logic graph, solder session or PCB,
-- whatever the puzzle's station uses). Returns the bench's puzzle record.
function PS.Load(b, p)
	local locked = {}
	local io = {}
	local preset = p.preset
	if preset.comps then
		local c = Model.New()
		c.bench.psuOn = true
		c.bench.psuVoltage = 5
		for _, e in ipairs(preset.comps) do
			-- { type, x, y, rot, "loose" | "bolted", props? }
			local comp = Model.AddComponent(c, e[1], e[2], e[3], e[4] or 0, typeof(e[6]) == "table" and e[6] or nil)
			assert(comp, "puzzle " .. p.id .. ": preset part " .. e[1] .. " does not fit")
			if e[5] ~= "loose" then locked[comp.id] = true end
		end
		for _, e in ipairs(preset.wires or {}) do
			local w = Model.AddWire(c, e[1], e[2], e[3] or 1)
			assert(w, "puzzle " .. p.id .. ": preset wire " .. e[1] .. "→" .. e[2] .. " is invalid")
			if e[4] ~= "loose" then locked[w.id] = true end
		end
		b.circuit = c
	end
	if preset.graph then
		local g = Graph.New()
		for _, e in ipairs(preset.graph) do
			assert(Graph.AddNode(g, e[1], e[3], e[4], e[2]), "puzzle " .. p.id .. ": preset block " .. e[1])
			table.insert(io, e[1] .. ":" .. e[2])
		end
		b.graph = Graph.Serialize(g)
	end
	if preset.solder then
		b.solder = assert(Solder.NewSession(preset.solder, false), "puzzle " .. p.id .. ": unknown solder board")
		b.heat = nil
	end
	if preset.pcb then
		b.pcb = Pcb.New(preset.pcb)
		b.pcbResult = nil
	end
	if p.files then
		local fs = FS.new()
		for path, text in pairs(p.files) do
			fs:Write(path, text, false)
		end
		b.piFiles = fs:Serialize()
	end
	if p.code then b.code[p.code.lang] = p.code.text end
	b.puzzle = { id = p.id, station = p.station, parts = table.clone(p.parts), locked = locked, io = io, code = p.code }
	return b.puzzle
end

-- the number the stars are given for: pieces / gates added, or the soldered board's quality
function PS.Score(b, p): number
	if p.metric == "quality" then return b.solder and b.solder.quality or 0 end
	if p.metric == "none" then return 0 end
	return Bench.PuzzlePieces(b)
end

-- Verify the bench's current board for its puzzle: passed, results, pieces, stars (0 when not solved).
-- `def` defaults to the loaded puzzle's definition.
function PS.Evaluate(b, def)
	local p = def or (b.puzzle and Puzzles.ById[b.puzzle.id])
	if not p then return false, { { ok = false, text = "No puzzle loaded" } }, 0, 0 end
	local passed, results = Checks.Run(p, Bench.MissionState(b))
	local score = PS.Score(b, p)
	return passed, results, score, passed and Puzzles.Stars(p, score) or 0
end

local function puzzleBench(player: Player, id)
	local b = Bench.ForPlayer(player, Check.String(id, "bench", 64), true)
	if not b.puzzleBench then Net.Fail("Puzzles are played at puzzle benches (Puzzle Arcade, lab taster benches)") end
	if b.owner ~= player.UserId then Net.Fail("Claim this bench first") end
	return b
end

----------------------------------------------------------------- daily challenge
PS.DailyCoins, PS.DailyXp, PS.StreakCoins, PS.StreakCap = 40, 40, 10, 7

function PS.Today(): number
	return math.floor(os.time() / 86400)
end

-- the day's puzzle: steps through the whole list (7 is coprime with the list length unless it is a multiple of 7)
function PS.DailyId(day: number): string
	local n = #Puzzles.List
	local step = (n % 7 == 0) and 5 or 7
	return Puzzles.List[(day * step) % n + 1].id
end

-- current streak as the player would see it today (it lapses after a missed day)
function PS.Streak(daily, today: number): number
	if daily.day == today or daily.day == today - 1 then return daily.streak end
	return 0
end

-- record a 3-star solve of today's puzzle; returns the bonus once per day (nil otherwise)
function PS.ClaimDaily(d, today: number)
	local daily = d.daily
	if daily.day == today then return nil end
	daily.streak = (daily.day == today - 1) and daily.streak + 1 or 1
	daily.day = today
	local extra = math.min(daily.streak, PS.StreakCap) - 1
	return { coins = PS.DailyCoins + extra * PS.StreakCoins, xp = PS.DailyXp, streak = daily.streak }
end

function PS.DailyInfo(d)
	local today = PS.Today()
	local p = Puzzles.ById[PS.DailyId(today)]
	return {
		id = p.id,
		title = p.title,
		lab = p.lab,
		done = d ~= nil and d.daily.day == today,
		streak = d and PS.Streak(d.daily, today) or 0,
		secondsLeft = (today + 1) * 86400 - os.time(),
		coins = PS.DailyCoins,
	}
end

-- the arcade's sign shows today's puzzle (checked every minute so it turns over at midnight UTC)
local function updateSign()
	local env = workspace:FindFirstChild("Environment")
	local arcade = env and env:FindFirstChild("PuzzleArcade")
	local sign = arcade and arcade:FindFirstChild("DailySign")
	local sub = sign and sign:FindFirstChild("Sub", true)
	if sub and sub:IsA("TextLabel") then
		local p = Puzzles.ById[PS.DailyId(PS.Today())]
		sub.Text = p.title .. " · " .. p.lab .. " · ★★★ for the bonus"
	end
end

function PS.Start()
	updateSign()
	task.spawn(function()
		while true do
			task.wait(60)
			pcall(updateSign)
		end
	end)
	Net.Handle("Puzzle.Daily", {
		rate = 2,
		handler = function(player)
			return PS.DailyInfo(Data.Get(player))
		end,
	})
	Net.Handle("Puzzle.List", {
		rate = 2,
		handler = function(player, payload)
			-- with a bench: only that bench's lab's puzzles
			local lab = nil
			if typeof(payload) == "table" and payload.bench ~= nil then
				local b = Bench.Get(Check.String(payload.bench, "bench", 64))
				lab = b and b.lab
			end
			local d = Data.Get(player)
			local out = {}
			for _, p in ipairs(Puzzles.List) do
				if lab == nil or p.lab == lab then
					local s = Puzzles.Public(p)
					s.best = d and d.puzzles[p.id] or 0
					table.insert(out, s)
				end
			end
			return out
		end,
	})
	Net.Handle("Puzzle.Start", {
		rate = 1,
		burst = 3,
		handler = function(player, payload)
			Check.Table(payload, "puzzle")
			local b = puzzleBench(player, payload.bench)
			local p = Puzzles.ById[Check.String(payload.puzzle, "puzzle", 40)]
			if not p then Net.Fail("Unknown puzzle") end
			if p.lab ~= b.lab then Net.Fail("Play this puzzle at a " .. p.lab .. " puzzle bench") end
			PS.Load(b, p)
			Bench.Broadcast(b, nil)
			return { puzzle = p.id }
		end,
	})
	Net.Handle("Puzzle.Submit", {
		rate = 0.5,
		burst = 2,
		handler = function(player, payload)
			Check.Table(payload, "submission")
			local b = puzzleBench(player, payload.bench)
			local d = Data.Get(player)
			if not d then Net.Fail("Profile not loaded") end
			local p = b.puzzle and Puzzles.ById[b.puzzle.id]
			if not p then Net.Fail("Pick a puzzle first") end
			local passed, results, pieces, stars = PS.Evaluate(b, p)
			local before = d.puzzles[p.id] or 0
			local reward = nil
			if passed and stars > before then
				local first = before == 0
				reward = { xp = (first and p.xp or 0) + (stars - before) * p.starXp, coins = first and p.coins or 0 }
				d.puzzles[p.id] = stars
				Progress.Award(player, { xp = reward.xp, coins = reward.coins, skill = "circuits" }, "puzzle " .. p.id)
				if first then Progress.Stat(player, "puzzlesSolved") end
				Progress.Stat(player, "puzzleStars", stars - before)
				log:Debug("%s solved %s: %d★ with %d pieces", player.Name, p.id, stars, pieces)
			end
			-- daily challenge: a 3-star solve of today's puzzle, once per day
			local daily = nil
			local today = PS.Today()
			if passed and stars == 3 and p.id == PS.DailyId(today) then
				daily = PS.ClaimDaily(d, today)
				if daily then
					Progress.Award(player, { xp = daily.xp, coins = daily.coins, skill = "circuits" }, "daily " .. p.id)
					Progress.Stat(player, "dailyDone")
					Data.MarkDirty(player)
				end
			end
			return {
				passed = passed,
				results = results,
				pieces = pieces,
				stars = stars,
				best = math.max(before, stars),
				reward = reward,
				daily = daily,
			}
		end,
	})
end

return PS
