-- CircuitVerse ProgressionService: coins, XP, skills, ranks, tiers, stats and achievements.
-- All rewards are granted here, server-side, in response to verified work.
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Config = require(OW.Shared.Config)
local Achievements = require(OW.Content.Achievements)
local Missions = require(OW.Content.Missions)
local Net = require(OW.Net.Net)
local Log = require(OW.Shared.Log)

local log = Log.new("Progress")
local P = {}
local Data

function P.Init(services)
	Data = services.Data
end

-- Highest tier available to a player: rank-based. (Sandbox benches never check this.)
function P.TierOf(data): number
	local rankIdx = Config.RankFromXp(data.xp)
	local tier = 0
	for _, t in ipairs(Config.Tiers) do
		if rankIdx >= t.rank then tier = math.max(tier, t.id) end
	end
	return tier
end

function P.PublicState(player: Player)
	local d = Data.Get(player)
	if not d then return nil end
	local rankIdx, rank = Config.RankFromXp(d.xp)
	local nextRank = Config.Ranks[rankIdx + 1]
	local skills = {}
	for _, s in ipairs(Config.Skills) do
		local xp = d.skills[s.id] or 0
		skills[s.id] = { xp = xp, level = Config.SkillLevelFromXp(xp) }
	end
	return {
		coins = d.coins,
		xp = d.xp,
		rank = rank.name,
		rankIndex = rankIdx,
		nextRankXp = nextRank and nextRank.xp or nil,
		tier = P.TierOf(d),
		skills = skills,
		missions = d.missions,
		puzzles = d.puzzles,
		achievements = d.achievements,
		inventory = d.inventory,
		upgrades = d.upgrades,
		cosmetics = d.cosmetics,
		equipped = d.equipped,
		settings = d.settings,
		projects = d.projects,
		tutorial = d.tutorial,
		stats = d.stats,
		passes = d.passes,
		persistent = player:GetAttribute("CVPersistent") == true,
	}
end

function P.Sync(player: Player)
	Net.Push(player, "profile", P.PublicState(player))
end

function P.Notify(player: Player, kind: string, title: string, text: string?)
	Net.Push(player, "notify", { kind = kind, title = title, text = text })
end

local function checkAchievements(player: Player, d)
	local rankIdx = Config.RankFromXp(d.xp)
	for _, a in ipairs(Achievements.List) do
		if not d.achievements[a.id] then
			local earned = false
			if a.stat and (d.stats[a.stat] or 0) >= a.gte then earned = true end
			if a.rank and rankIdx >= a.rank then earned = true end
			if a.tierComplete then
				earned = true
				for _, m in ipairs(Missions.ForTier(a.tierComplete)) do
					if not d.missions[m.id] then
						earned = false
						break
					end
				end
			end
			if earned then
				d.achievements[a.id] = os.time()
				d.coins += a.coins or 0
				P.Notify(player, "achievement", "Achievement: " .. a.name, a.desc .. (a.coins and ("  +" .. a.coins .. " coins") or ""))
			end
		end
	end
end

-- reward = { coins = n, xp = n, skill = id, skillXp = n }
function P.Award(player: Player, reward, reason: string)
	local d = Data.Get(player)
	if not d then return end
	local beforeRank = Config.RankFromXp(d.xp)
	local beforeTier = P.TierOf(d)
	d.coins = math.min(1e9, d.coins + math.max(0, reward.coins or 0))
	d.xp = math.min(1e9, d.xp + math.max(0, reward.xp or 0))
	if reward.skill then d.skills[reward.skill] = (d.skills[reward.skill] or 0) + math.max(0, reward.skillXp or reward.xp or 0) end
	Data.MarkDirty(player)
	local afterRank, rank = Config.RankFromXp(d.xp)
	if afterRank > beforeRank then
		P.Notify(player, "rank", "Promoted: " .. rank.name, "New parts and lab rewards are unlocked.")
		player:SetAttribute("CVRank", rank.name)
	end
	local afterTier = P.TierOf(d)
	if afterTier > beforeTier then
		local t = Config.Tiers[afterTier + 1]
		-- every lab is open to try; a tier unlocks its missions' rewards and its parts
		P.Notify(player, "tier", "Tier " .. afterTier .. " unlocked", t.name .. ": its missions now pay out and its parts are in the shop.")
	end
	player:SetAttribute("CVTier", afterTier)
	checkAchievements(player, d)
	log:Debug("%s +%d coins +%d xp (%s)", player.Name, reward.coins or 0, reward.xp or 0, reason)
	P.Sync(player)
end

function P.Stat(player: Player, name: string, inc: number?)
	local d = Data.Get(player)
	if not d then return end
	d.stats[name] = (d.stats[name] or 0) + (inc or 1)
	Data.MarkDirty(player)
	local before = 0
	for _ in pairs(d.achievements) do
		before += 1
	end
	checkAchievements(player, d)
	local after = 0
	for _ in pairs(d.achievements) do
		after += 1
	end
	if after ~= before then P.Sync(player) end
end

function P.Start()
	Data.ProfileLoaded:Connect(function(player, d)
		local _, rank = Config.RankFromXp(d.xp)
		player:SetAttribute("CVRank", rank.name)
		player:SetAttribute("CVTier", P.TierOf(d))
		local ls = Instance.new("Folder")
		ls.Name = "leaderstats"
		local r = Instance.new("StringValue")
		r.Name = "Rank"
		r.Value = rank.name
		r.Parent = ls
		local m = Instance.new("IntValue")
		m.Name = "Missions"
		local n = 0
		for _ in pairs(d.missions) do
			n += 1
		end
		m.Value = n
		m.Parent = ls
		ls.Parent = player
		player:GetAttributeChangedSignal("CVRank"):Connect(function()
			r.Value = player:GetAttribute("CVRank")
		end)
		P.Sync(player)
		if not player:GetAttribute("CVPersistent") then
			P.Notify(player, "warn", "Progress is not being saved", "DataStores are unavailable on this server (Studio without API access?).")
		end
	end)
	Net.Handle("Profile.Get", {
		rate = 2,
		handler = function(player)
			return P.PublicState(player)
		end,
	})
	Net.Handle("Settings.Set", {
		rate = 3,
		handler = function(player, payload)
			local d = Data.Get(player)
			if not d or typeof(payload) ~= "table" then return nil end
			for k, def in pairs(d.settings) do
				local v = payload[k]
				if v ~= nil and typeof(v) == typeof(def) then
					if typeof(v) == "number" then
						if v == v then d.settings[k] = math.clamp(v, 0, 2) end
					elseif typeof(v) == "string" then
						if #v <= 20 then d.settings[k] = v end
					else
						d.settings[k] = v
					end
				end
			end
			Data.MarkDirty(player)
			return d.settings
		end,
	})
	Net.Handle("Tutorial.Step", {
		rate = 2,
		handler = function(player, step)
			local d = Data.Get(player)
			if not d or typeof(step) ~= "number" then return nil end
			d.tutorial.step = math.clamp(math.floor(step), 1, 100)
			if step >= 99 then d.tutorial.done = true end
			Data.MarkDirty(player)
			return d.tutorial
		end,
	})
end

return P
