-- CircuitVerse SocialService: personal workshop plots, the simulated device network between benches,
-- global leaderboards and the weekly engineering challenge.
--  * Each player gets a personal workshop plot (benches with a PersonalSlot attribute) on join.
--  * Simulated Wi-Fi messages are rate-limited and filtered before other players can see them.
--  * Leaderboards use OrderedDataStores when available; they are never the core loop.
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")

local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Config = require(OW.Shared.Config)
local Missions = require(OW.Content.Missions)
local Net = require(OW.Net.Net)
local Check = require(OW.Net.Check)
local Log = require(OW.Shared.Log)

local log = Log.new("Social")
local Social = {}
local Data, Bench, Progress, Projects

local plots = {} -- slot -> userId
local leaderboard = { xp = {}, challenge = {} }

function Social.Init(services)
	Data, Bench, Progress, Projects = services.Data, services.Bench, services.Progression, services.Projects
end

local function plotBenches(slot)
	local out = {}
	for _, m in ipairs(CollectionService:GetTagged("CVBench")) do
		if m:GetAttribute("PersonalSlot") == slot then table.insert(out, m) end
	end
	return out
end

local function assignPlot(player: Player)
	for slot = 1, 8 do
		if not plots[slot] and #plotBenches(slot) > 0 then
			plots[slot] = player.UserId
			for _, m in ipairs(plotBenches(slot)) do
				local b = Bench.Get(m:GetAttribute("BenchId"))
				if b then Bench.Claim(b, player) end
			end
			local sign = workspace:FindFirstChild("Plot" .. slot .. "Sign", true)
			if sign and sign:FindFirstChildWhichIsA("SurfaceGui", true) then
				local label = sign:FindFirstChildWhichIsA("TextLabel", true)
				if label then label.Text = player.DisplayName .. "'s Workshop" end
			end
			player:SetAttribute("CVPlot", slot)
			return slot
		end
	end
	return nil
end

local function freePlot(player: Player)
	for slot, uid in pairs(plots) do
		if uid == player.UserId then
			plots[slot] = nil
			for _, m in ipairs(plotBenches(slot)) do
				local b = Bench.Get(m:GetAttribute("BenchId"))
				if b then
					b.owner = nil
					b.collaborators = {}
					Bench.Broadcast(b, nil)
				end
			end
			local sign = workspace:FindFirstChild("Plot" .. slot .. "Sign", true)
			local label = sign and sign:FindFirstChildWhichIsA("TextLabel", true)
			if label then label.Text = "Workshop " .. slot .. " · free" end
		end
	end
end

-- weekly featured challenge: a contract template with a fixed weekly seed; fastest submit wins
local function weeklyChallenge()
	local week = math.floor(os.time() / (7 * 86400))
	local c = Missions.GenerateContracts(week * 7919, 3, 1)[1]
	return week, c
end
Social.WeeklyChallenge = weeklyChallenge

-- Leaderboards refresh every 2 minutes; cache display names so each refresh doesn't make 20 web calls.
local nameCache: { [number]: string } = {}
local function nameOf(uid: number?): string?
	if not uid then return nil end
	if nameCache[uid] then return nameCache[uid] end
	local online = Players:GetPlayerByUserId(uid)
	if online then
		nameCache[uid] = online.Name
		return online.Name
	end
	local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, uid)
	if ok and name then nameCache[uid] = name end
	return ok and name or nil
end

local function refreshLeaderboards()
	local ok, ods = pcall(function()
		return game:GetService("DataStoreService"):GetOrderedDataStore("CircuitVerse_XP_v1")
	end)
	if not ok or not Data.IsPersistent() then return end
	for _, p in ipairs(Players:GetPlayers()) do
		local d = Data.Get(p)
		if d then pcall(ods.SetAsync, ods, "u_" .. p.UserId, math.floor(d.xp)) end
	end
	local okPage, pages = pcall(ods.GetSortedAsync, ods, false, 10)
	if okPage then
		local out = {}
		for _, e in ipairs(pages:GetCurrentPage()) do
			local uid = tonumber(string.sub(e.key, 3))
			local _, rank = Config.RankFromXp(e.value)
			table.insert(out, { name = nameOf(uid) or ("#" .. tostring(uid)), xp = e.value, rank = rank.name })
		end
		leaderboard.xp = out
		Net.PushAll("leaderboard", leaderboard)
	end
	local week = weeklyChallenge()
	local okC, cds = pcall(function()
		return game:GetService("DataStoreService"):GetOrderedDataStore("CircuitVerse_Challenge_" .. week)
	end)
	if okC then
		local okP, cp = pcall(cds.GetSortedAsync, cds, true, 10)
		if okP then
			local out = {}
			for _, e in ipairs(cp:GetCurrentPage()) do
				local uid = tonumber(string.sub(e.key, 3))
				table.insert(out, { name = nameOf(uid) or "?", seconds = e.value / 10 })
			end
			leaderboard.challenge = out
		end
	end
end

function Social.Start()
	Players.PlayerAdded:Connect(function(p)
		Data.WaitFor(p, 30)
		if p.Parent then
			local slot = assignPlot(p)
			if slot then Progress.Notify(p, "info", "Your workshop is ready", "Workshop " .. slot .. " in the Collaboration Hall is yours.") end
		end
	end)
	for _, p in ipairs(Players:GetPlayers()) do
		task.spawn(assignPlot, p)
	end
	Players.PlayerRemoving:Connect(freePlot)

	-- simulated Wi-Fi / network relay between running programs
	Net.Handle("Net.Send", {
		rate = 5,
		burst = 10,
		handler = function(player, payload)
			Check.Table(payload, "message")
			local ch = Check.String(payload.ch, "channel", 24)
			if not string.match(ch, "^[%w_%-]+$") then Net.Fail("Channel names use letters, digits, - and _") end
			local msg = Check.String(payload.msg, "message", 120)
			local own = { ch = ch, msg = msg, from = player.UserId }
			Net.Push(player, "netmsg", own)
			-- other players only receive filtered text
			local others = {}
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= player then table.insert(others, p) end
			end
			if #others > 0 then
				local safe = string.match(msg, "^[%d%.,:;%-%+ eE]*$") and msg or Projects.FilterForAll(msg, player.UserId)
				if safe then
					for _, p in ipairs(others) do
						Net.Push(p, "netmsg", { ch = ch, msg = safe, from = player.UserId })
					end
				end
			end
		end,
	})

	Net.Handle("Social.Leaderboard", {
		rate = 0.5,
		handler = function()
			local week, c = weeklyChallenge()
			return { boards = leaderboard, challenge = { week = week, title = c.title, brief = c.brief, station = c.station } }
		end,
	})
	Net.Handle("Challenge.Start", {
		rate = 0.2,
		handler = function(player)
			player:SetAttribute("CVChallengeStart", os.clock())
			local _, c = weeklyChallenge()
			return { id = c.id, title = c.title, brief = c.brief, station = c.station }
		end,
	})
	Net.Handle("Challenge.Submit", {
		rate = 0.3,
		handler = function(player, benchId)
			local started = player:GetAttribute("CVChallengeStart")
			if not started then Net.Fail("Start the challenge first") end
			local b = Bench.ForPlayer(player, Check.String(benchId, "bench", 64), true)
			local _, c = weeklyChallenge()
			local Checks = require(OW.Content.MissionChecks)
			local passed, results = Checks.Run(c, Bench.MissionState(b))
			if not passed then return { passed = false, results = results } end
			local seconds = math.floor((os.clock() - started) * 10)
			player:SetAttribute("CVChallengeStart", nil)
			local week = weeklyChallenge()
			local ok, cds = pcall(function()
				return game:GetService("DataStoreService"):GetOrderedDataStore("CircuitVerse_Challenge_" .. week)
			end)
			if ok and Data.IsPersistent() then
				pcall(cds.UpdateAsync, cds, "u_" .. player.UserId, function(old)
					if old and old <= seconds then return nil end
					return seconds
				end)
			end
			Progress.Award(player, { coins = 50, xp = 40, skill = c.skill }, "weekly challenge")
			return { passed = true, results = results, seconds = seconds / 10 }
		end,
	})
	task.spawn(function()
		while true do
			pcall(refreshLeaderboards)
			task.wait(120)
		end
	end)
	log:Debug("ready")
end

return Social
