-- CircuitVerse MissionService: verifies missions and procedurally generated contracts by simulating
-- the submitting player's bench on the server, then grants rewards exactly once.
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Missions = require(OW.Content.Missions)
local Checks = require(OW.Content.MissionChecks)
local Net = require(OW.Net.Net)
local Check = require(OW.Net.Check)
local Log = require(OW.Shared.Log)

local log = Log.new("Missions")
local MS = {}
local Data, Progress, Bench

local SENSOR_TYPES = { ldr = true, tmp36 = true, thermistor = true, pir = true, ultrasonic = true, imu = true, env_sensor = true }

function MS.Init(services)
	Data, Progress, Bench = services.Data, services.Progression, services.Bench
end

local function contractsFor(player: Player)
	local d = Data.Get(player)
	local day = math.floor(os.time() / 86400)
	local seed = day * 1000003 + player.UserId % 1000003
	return Missions.GenerateContracts(seed, Progress.TierOf(d), 3), day
end

local function strip(def)
	-- client-safe view (no functions)
	return {
		id = def.id,
		tier = def.tier,
		title = def.title,
		brief = def.brief,
		station = def.station,
		xp = def.xp,
		coins = def.coins,
		company = def.company,
		skill = def.skill,
	}
end

local function statsFor(player, mission, benchState)
	Progress.Stat(player, "missionsDone")
	if mission.contract then Progress.Stat(player, "contractsDone") end
	for _, c in ipairs(mission.checks) do
		if c.type == "ledLit" or c.type == "seriesLeds" or c.type == "parallelLeds" then
			Progress.Stat(player, "ledMissions")
			break
		end
	end
	if mission.skill == "digital" or mission.skill == "fpga" then Progress.Stat(player, "digitalMissions") end
	if benchState.circuit and benchState.circuit.c then
		for _, row in ipairs(benchState.circuit.c) do
			if SENSOR_TYPES[row[2]] then
				Progress.Stat(player, "sensorMissions")
				break
			end
		end
	end
end

function MS.Start()
	Net.Handle("Contracts.List", {
		rate = 1,
		handler = function(player)
			local list = contractsFor(player)
			local d = Data.Get(player)
			local out = {}
			for _, c in ipairs(list) do
				local s = strip(c)
				s.done = d.contracts.done[c.id] == true
				table.insert(out, s)
			end
			return out
		end,
	})
	Net.Handle("Mission.Submit", {
		rate = 0.4,
		burst = 2,
		handler = function(player, payload)
			Check.Table(payload, "submission")
			local mid = Check.String(payload.mission, "mission", 60)
			local bench = Bench.ForPlayer(player, Check.String(payload.bench, "bench", 64), true)
			local d = Data.Get(player)
			if not d then Net.Fail("Profile not loaded") end
			local mission = Missions.ById[mid]
			if not mission then
				for _, c in ipairs((contractsFor(player))) do
					if c.id == mid then mission = c end
				end
			end
			if not mission then Net.Fail("Unknown or expired mission") end
			-- gate rewards, not access: anyone may try any mission; above the player's tier it is verified but the
			-- reward waits until they reach that tier (submitting again then claims it)
			local early = mission.tier > Progress.TierOf(d)
			if mission.station ~= bench.kind and not (mission.station == "breadboard" and bench.kind == "embedded") then
				Net.Fail("Submit this mission from a " .. mission.station .. " workstation")
			end
			local state = Bench.MissionState(bench)
			local t0 = os.clock()
			local passed, results = Checks.Run(mission, state)
			local elapsed = os.clock() - t0
			if elapsed > 2 then log:Warn("mission %s verification took %.2fs", mid, elapsed) end
			local reward = nil
			if passed and early then return { passed = true, results = results, heldTier = mission.tier } end
			if passed then
				local already = mission.contract and d.contracts.done[mission.id] or d.missions[mission.id]
				if not already then
					if mission.contract then
						d.contracts.done[mission.id] = true
					else
						d.missions[mission.id] = os.time()
					end
					reward = { coins = mission.coins, xp = mission.xp }
					Progress.Award(player, { coins = mission.coins, xp = mission.xp, skill = mission.skill }, "mission " .. mission.id)
					statsFor(player, mission, state)
					local ls = player:FindFirstChild("leaderstats")
					if ls and ls:FindFirstChild("Missions") then
						ls.Missions.Value += 1
					end
				end
			end
			return { passed = passed, results = results, reward = reward, repeatRun = passed and reward == nil }
		end,
	})
end

return MS
