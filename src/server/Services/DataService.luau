-- CircuitVerse DataService: persistent player profiles.
--  * UpdateAsync with a session lock (jobId + timestamp) so two servers never write one profile.
--  * Exponential-backoff retries, schema versioning + migration, sanitisation of loaded data.
--  * Autosave every 120 s, save on leave, save-all on BindToClose.
--  * If DataStores are unavailable (e.g. Studio without API access) the player gets a temporary
--    profile and a clear warning; nothing is silently lost.
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Config = require(OW.Shared.Config)
local Log = require(OW.Shared.Log)
local Signal = require(OW.Shared.Signal)

local log = Log.new("Data")
local DataService = {}
DataService.ProfileLoaded = Signal.new()

local STORE_NAME = "CircuitVerse_Profiles_v1"
local PROJECT_STORE = "CircuitVerse_Projects_v1"
local LOCK_TIMEOUT = 300 -- seconds after which a stale lock may be taken over
local AUTOSAVE = 120

local profiles: { [Player]: any } = {}
local store, projectStore
local available = true

local function template()
	return {
		v = Config.DataVersion,
		coins = Config.Limits.StartingCoins,
		xp = 0,
		skills = {},
		stats = {},
		inventory = {
			resistor = 20,
			led_red = 10,
			led_green = 5,
			button = 4,
			capacitor_ceramic = 4,
			diode = 4,
			potentiometer = 1,
			switch_slide = 2,
			battery_9v = 1,
		},
		upgrades = {},
		cosmetics = {},
		equipped = {},
		missions = {},
		puzzles = {}, -- puzzle id -> best stars (1..3)
		daily = { day = 0, streak = 0 }, -- last UTC day the daily challenge was solved, and the streak then
		contracts = { seed = 0, done = {} },
		achievements = {},
		projects = {}, -- slot -> { name, kind, t, size }
		settings = { music = 0.4, sfx = 0.8, env = 0.6, assist = false, uiScale = 1, theme = "default" },
		tutorial = { step = 1, done = false },
		passes = {},
		receipts = {}, -- recent developer-product PurchaseIds (idempotency)
		firstJoin = os.time(),
		lastJoin = os.time(),
		playtime = 0,
	}
end
DataService.Template = template

-- Migrations from older schema versions.
local MIGRATIONS = {
	[1] = function(d)
		d.skills = d.skills or {}
		d.stats = d.stats or {}
		d.v = 2
	end,
	[2] = function(d)
		d.contracts = d.contracts or { seed = 0, done = {} }
		d.equipped = d.equipped or {}
		d.v = 3
	end,
}

-- Copy only known keys with the right types from untrusted/old data onto the template.
local function sanitize(raw)
	local d = template()
	if typeof(raw) ~= "table" then return d end
	local v = tonumber(raw.v) or 1
	while v < Config.DataVersion and MIGRATIONS[v] do
		MIGRATIONS[v](raw)
		v = raw.v
	end
	local function num(x, lo, hi, def)
		if typeof(x) ~= "number" or x ~= x then return def end
		return math.clamp(x, lo, hi)
	end
	d.coins = num(raw.coins, 0, 1e9, d.coins)
	d.xp = num(raw.xp, 0, 1e9, 0)
	d.playtime = num(raw.playtime, 0, 1e10, 0)
	d.firstJoin = num(raw.firstJoin, 0, 1e11, d.firstJoin)
	for _, key in ipairs({ "skills", "stats", "inventory" }) do
		if typeof(raw[key]) == "table" then
			for k, x in pairs(raw[key]) do
				if typeof(k) == "string" and #k <= 40 then d[key][k] = num(x, 0, 1e9, 0) end
			end
		end
	end
	for _, key in ipairs({ "upgrades", "cosmetics", "missions", "achievements", "passes" }) do
		if typeof(raw[key]) == "table" then
			for k, x in pairs(raw[key]) do
				if typeof(k) == "string" and #k <= 60 and (x == true or typeof(x) == "number") then d[key][k] = x end
			end
		end
	end
	if typeof(raw.daily) == "table" then
		d.daily.day = num(raw.daily.day, 0, 1e7, 0)
		d.daily.streak = num(raw.daily.streak, 0, 1e5, 0)
	end
	if typeof(raw.puzzles) == "table" then
		for k, x in pairs(raw.puzzles) do
			if typeof(k) == "string" and #k <= 40 and typeof(x) == "number" then d.puzzles[k] = math.clamp(math.floor(x), 0, 3) end
		end
	end
	if typeof(raw.equipped) == "table" then
		for k, x in pairs(raw.equipped) do
			if typeof(k) == "string" and typeof(x) == "string" and #x <= 60 then d.equipped[k] = x end
		end
	end
	if typeof(raw.contracts) == "table" then
		d.contracts.seed = num(raw.contracts.seed, 0, 1e12, 0)
		if typeof(raw.contracts.done) == "table" then
			for k, x in pairs(raw.contracts.done) do
				if typeof(k) == "string" and x == true then d.contracts.done[k] = true end
			end
		end
	end
	if typeof(raw.projects) == "table" then
		for slot, meta in pairs(raw.projects) do
			local s = tonumber(slot)
			if s and s >= 1 and s <= Config.Limits.ProjectSlotsPass and typeof(meta) == "table" and typeof(meta.name) == "string" then
				d.projects[tostring(s)] = {
					name = string.sub(meta.name, 1, 40),
					kind = tostring(meta.kind or "bench"),
					t = num(meta.t, 0, 1e11, 0),
					size = num(meta.size, 0, 1e6, 0),
					share = typeof(meta.share) == "string" and meta.share or nil,
				}
			end
		end
	end
	if typeof(raw.settings) == "table" then
		for k, def in pairs(d.settings) do
			local x = raw.settings[k]
			if typeof(x) == typeof(def) then
				if typeof(x) == "number" then
					d.settings[k] = num(x, 0, 2, def)
				else
					d.settings[k] = x
				end
			end
		end
	end
	if typeof(raw.receipts) == "table" then
		for _, r in ipairs(raw.receipts) do
			if typeof(r) == "string" and #r <= 64 and #d.receipts < 100 then table.insert(d.receipts, r) end
		end
	end
	if typeof(raw.tutorial) == "table" then
		d.tutorial.step = num(raw.tutorial.step, 1, 100, 1)
		d.tutorial.done = raw.tutorial.done == true
	end
	return d
end
DataService.Sanitize = sanitize

local function retry(what: string, fn)
	local delay = 1
	for attempt = 1, 5 do
		local ok, res = pcall(fn)
		if ok then return true, res end
		log:Warn("%s failed (attempt %d): %s", what, attempt, tostring(res))
		if string.find(tostring(res), "403") or string.find(tostring(res), "not allowed") or string.find(tostring(res), "API access") then return false, res end
		task.wait(delay)
		delay = math.min(delay * 2, 8)
	end
	return false, "retries exhausted"
end

local function key(userId: number)
	return "u_" .. userId
end

function DataService.Init()
	local ok, err = pcall(function()
		store = DataStoreService:GetDataStore(STORE_NAME)
		projectStore = DataStoreService:GetDataStore(PROJECT_STORE)
	end)
	if not ok then
		available = false
		log:Warn("DataStores unavailable: %s. Profiles will not persist this session.", tostring(err))
	end
end

function DataService.IsPersistent(): boolean
	return available
end

local function load(player: Player)
	if not available then return sanitize(nil), false end
	local data, locked = nil, false
	for attempt = 1, 4 do
		local ok, res = retry("load " .. player.UserId, function()
			return store:UpdateAsync(key(player.UserId), function(old)
				old = old or template()
				local lock = old.lock
				if lock and lock.job ~= game.JobId and os.time() - (lock.t or 0) < LOCK_TIMEOUT then
					locked = true
					return nil -- do not write; another server owns the session
				end
				locked = false
				old.lock = { job = game.JobId, t = os.time() }
				return old
			end)
		end)
		if not ok then
			available = false
			log:Warn("Profile store failed for %s; using a temporary profile", player.Name)
			return sanitize(nil), false
		end
		if not locked then
			data = res
			break
		end
		log:Info("Profile of %s is locked by another server, waiting (%d)", player.Name, attempt)
		task.wait(5)
	end
	if locked then
		-- the other server most likely crashed: take the lock over
		local ok, res = retry("steal lock " .. player.UserId, function()
			return store:UpdateAsync(key(player.UserId), function(old)
				old = old or template()
				old.lock = { job = game.JobId, t = os.time() }
				return old
			end)
		end)
		data = ok and res or nil
	end
	return sanitize(data), true
end

function DataService.Save(player: Player, release: boolean?)
	local prof = profiles[player]
	if not prof or not prof.persistent then return false end
	local data = table.clone(prof.data)
	data.lastJoin = os.time()
	local ok = retry("save " .. player.UserId, function()
		return store:UpdateAsync(key(player.UserId), function(old)
			if old and old.lock and old.lock.job ~= game.JobId then
				log:Warn("Refusing to save %s: lock owned by another server", player.Name)
				return nil
			end
			data.lock = (not release) and { job = game.JobId, t = os.time() } or nil
			return data
		end)
	end)
	if ok then prof.dirty = false end
	return ok
end

function DataService.Get(player: Player)
	local p = profiles[player]
	return p and p.data
end

function DataService.WaitFor(player: Player, timeout: number?)
	local t0 = os.clock()
	while not profiles[player] and player.Parent and os.clock() - t0 < (timeout or 30) do
		task.wait(0.1)
	end
	return profiles[player] and profiles[player].data
end

function DataService.MarkDirty(player: Player)
	local p = profiles[player]
	if p then p.dirty = true end
end

-- Atomic in-memory update helper; returns whatever fn returns.
function DataService.Update(player: Player, fn)
	local p = profiles[player]
	if not p then return nil end
	local r = fn(p.data)
	p.dirty = true
	return r
end

----------------------------------------------------------------- project blobs (separate keys)
local function projectKey(userId: number, slot: number)
	return "p_" .. userId .. "_" .. slot
end

function DataService.SaveProject(player: Player, slot: number, blob)
	local json = HttpService:JSONEncode(blob)
	if #json > Config.Limits.MaxProjectBytes then return false, "Project is too large to save (" .. #json .. " bytes)" end
	if not available then
		local p = profiles[player]
		p.tempProjects = p.tempProjects or {}
		p.tempProjects[slot] = json
		return true, #json
	end
	local ok, err = retry("project save", function()
		projectStore:SetAsync(projectKey(player.UserId, slot), json, { player.UserId })
	end)
	if not ok then return false, "Could not reach the save server: " .. tostring(err) end
	return true, #json
end

function DataService.LoadProject(player: Player, slot: number)
	local json
	if not available then
		local p = profiles[player]
		json = p and p.tempProjects and p.tempProjects[slot]
	else
		local ok, res = retry("project load", function()
			return projectStore:GetAsync(projectKey(player.UserId, slot))
		end)
		if not ok then return nil, "Could not reach the save server" end
		json = res
	end
	if typeof(json) ~= "string" then return nil, "Empty slot" end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, json)
	if not ok then return nil, "Project data is corrupted" end
	return data
end

function DataService.DeleteProject(player: Player, slot: number)
	if not available then
		local p = profiles[player]
		if p.tempProjects then p.tempProjects[slot] = nil end
		return true
	end
	return retry("project delete", function()
		projectStore:RemoveAsync(projectKey(player.UserId, slot))
	end)
end

-- Generic small JSON store access for other services (shares, receipts, leaderboards).
function DataService.Store(name: string)
	if not available then return nil end
	local ok, s = pcall(DataStoreService.GetDataStore, DataStoreService, name)
	return ok and s or nil
end
DataService.Retry = retry

----------------------------------------------------------------- lifecycle
function DataService.Start()
	local function onJoin(player: Player)
		local data, persistent = load(player)
		if not player.Parent then return end
		data.lastJoin = os.time()
		profiles[player] = { data = data, dirty = false, persistent = persistent, joined = os.clock() }
		player:SetAttribute("CVPersistent", persistent)
		DataService.ProfileLoaded:Fire(player, data)
	end
	Players.PlayerAdded:Connect(onJoin)
	for _, p in ipairs(Players:GetPlayers()) do
		task.spawn(onJoin, p)
	end
	Players.PlayerRemoving:Connect(function(player)
		local p = profiles[player]
		if p then
			p.data.playtime += os.clock() - p.joined
			DataService.Save(player, true)
			profiles[player] = nil
		end
	end)
	game:BindToClose(function()
		if RunService:IsStudio() and not available then return end
		for player in pairs(profiles) do
			task.spawn(function()
				DataService.Save(player, true)
			end)
		end
		local t0 = os.clock()
		while os.clock() - t0 < 20 do
			local pending = false
			for _, p in pairs(profiles) do
				if p.dirty then pending = true end
			end
			if not pending then break end
			task.wait(0.5)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE)
			for player, p in pairs(profiles) do
				if p.dirty then task.spawn(DataService.Save, player) end
			end
		end
	end)
end

return DataService
