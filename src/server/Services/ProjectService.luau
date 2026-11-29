-- CircuitVerse ProjectService: save, load, delete and share bench projects. A project is structured,
-- validated data (circuit, code, logic graph, Pi files, PCB), never serialized Instances.
-- Shared projects get a 6-character code; names shown to others pass TextService filtering.
local TextService = game:GetService("TextService")
local Players = game:GetService("Players")

local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Config = require(OW.Shared.Config)
local Model = require(OW.Simulation.CircuitModel)
local Graph = require(OW.Simulation.LogicGraph)
local Pcb = require(OW.Simulation.PcbModel)
local FS = require(OW.Simulation.VirtualFS)
local Net = require(OW.Net.Net)
local Check = require(OW.Net.Check)
local Log = require(OW.Shared.Log)

local log = Log.new("Projects")
local PS = {}
local Data, Bench, Progress
local SHARE_STORE = "CircuitVerse_Shared_v1"
local recentShares = {} -- in-server showcase (most recent first)
local localShares = {} -- fallback when DataStores are unavailable

function PS.Init(services)
	Data, Bench, Progress = services.Data, services.Bench, services.Progression
end

local function slotLimit(player: Player): number
	local d = Data.Get(player)
	local n = Config.Limits.ProjectSlotsBase
	if d and d.passes.extra_slots then n = Config.Limits.ProjectSlotsPass end
	if d and d.upgrades["up:big_storage"] then
		n += 4
	end
	return math.min(n, Config.Limits.ProjectSlotsPass)
end

local function snapshot(b)
	return {
		v = 1,
		kind = b.kind,
		circuit = Model.Serialize(b.circuit),
		code = b.code,
		graph = b.graph,
		piFiles = b.piFiles,
		pcb = b.pcb and Pcb.Serialize(b.pcb) or nil,
	}
end

-- Apply untrusted project data to a bench through the validating deserializers.
local function apply(b, data, player: Player)
	if typeof(data) ~= "table" then Net.Fail("Project data is invalid") end
	local circuit, problems = Model.Deserialize(data.circuit)
	if not b.sandbox then
		-- career benches: only allow parts the player owns (or the bench fixture)
		local d = Data.Get(player)
		local need = {}
		for _, c in pairs(circuit.comps) do
			if c.type ~= b.fixture then need[c.type] = (need[c.type] or 0) + 1 end
		end
		for typeId, n in pairs(need) do
			if (d.inventory[typeId] or 0) < n then
				Net.Fail("You need " .. n .. "× " .. typeId .. " to load this here. Use a sandbox bench to load any project.")
			end
		end
		for typeId, n in pairs(need) do
			d.inventory[typeId] -= n
		end
		for _, c in pairs(b.circuit.comps) do
			if c.type ~= b.fixture then d.inventory[c.type] = (d.inventory[c.type] or 0) + 1 end
		end
		Data.MarkDirty(player)
	end
	b.circuit = circuit
	Bench.ApplyFixture(b)
	if typeof(data.code) == "table" then
		for _, lang in ipairs({ "clite", "pylite", "verilite", "asm" }) do
			local s = data.code[lang]
			b.code[lang] = (typeof(s) == "string") and string.sub(s, 1, Config.Limits.MaxCodeLength) or ""
		end
	end
	if typeof(data.graph) == "table" then b.graph = Graph.Serialize(Graph.Deserialize(data.graph)) end
	if typeof(data.piFiles) == "table" then b.piFiles = FS.Deserialize(data.piFiles):Serialize() end
	if typeof(data.pcb) == "table" then
		b.pcb = Pcb.Deserialize(data.pcb)
		b.pcb.manufactured = false
	end
	Bench.Broadcast(b, nil)
	return problems
end

local function filterForAll(text: string, fromUserId: number): string?
	local ok, res = pcall(function()
		return TextService:FilterStringAsync(text, fromUserId):GetNonChatStringForBroadcastAsync()
	end)
	return ok and res or nil
end
PS.FilterForAll = filterForAll

local CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
local function newCode(): string
	local rng = Random.new()
	local s = ""
	for _ = 1, 6 do
		local i = rng:NextInteger(1, #CODE_CHARS)
		s ..= string.sub(CODE_CHARS, i, i)
	end
	return s
end

function PS.Start()
	Net.Handle("Project.List", {
		rate = 2,
		handler = function(player)
			local d = Data.Get(player)
			return { slots = slotLimit(player), projects = d and d.projects or {}, showcase = recentShares }
		end,
	})
	Net.Handle("Project.Save", {
		rate = 0.5,
		burst = 2,
		handler = function(player, payload)
			Check.Table(payload, "save")
			local slot = Check.Int(payload.slot, "slot", 1, slotLimit(player))
			local name = Check.String(payload.name, "name", 40, 1)
			local b = Bench.ForPlayer(player, Check.String(payload.bench, "bench", 64), true)
			local ok, size = Data.SaveProject(player, slot, snapshot(b))
			if not ok then Net.Fail(size) end
			local d = Data.Get(player)
			d.projects[tostring(slot)] = { name = name, kind = b.kind, t = os.time(), size = size }
			Data.MarkDirty(player)
			Progress.Sync(player)
			return { slot = slot, size = size }
		end,
	})
	Net.Handle("Project.Load", {
		rate = 0.5,
		burst = 2,
		handler = function(player, payload)
			Check.Table(payload, "load")
			local slot = Check.Int(payload.slot, "slot", 1, Config.Limits.ProjectSlotsPass)
			local b = Bench.ForPlayer(player, Check.String(payload.bench, "bench", 64), true)
			local data, err = Data.LoadProject(player, slot)
			if not data then Net.Fail(err) end
			if data.kind and data.kind ~= b.kind and not (data.kind == "breadboard" and b.kind == "embedded") then
				Net.Fail("This project was made on a " .. tostring(data.kind) .. " bench")
			end
			local problems = apply(b, data, player)
			return { problems = problems }
		end,
	})
	Net.Handle("Project.Delete", {
		rate = 1,
		handler = function(player, slot)
			slot = Check.Int(slot, "slot", 1, Config.Limits.ProjectSlotsPass)
			Data.DeleteProject(player, slot)
			local d = Data.Get(player)
			d.projects[tostring(slot)] = nil
			Data.MarkDirty(player)
			Progress.Sync(player)
		end,
	})
	Net.Handle("Project.Share", {
		rate = 0.2,
		burst = 2,
		handler = function(player, payload)
			Check.Table(payload, "share")
			local b = Bench.ForPlayer(player, Check.String(payload.bench, "bench", 64), true)
			local rawName = Check.String(payload.name, "name", 40, 1)
			local name = filterForAll(rawName, player.UserId)
			if not name then Net.Fail("Could not check the project name. Try again in a moment") end
			local code = newCode()
			local blob = { owner = player.UserId, ownerName = player.DisplayName, name = name, t = os.time(), data = snapshot(b) }
			local store = Data.Store(SHARE_STORE)
			if store then
				local ok = Data.Retry("share", function()
					store:SetAsync(code, blob)
				end)
				if not ok then Net.Fail("Could not reach the share server") end
			else
				localShares[code] = blob
			end
			table.insert(recentShares, 1, { code = code, name = name, ownerName = player.DisplayName, kind = b.kind, t = os.time() })
			while #recentShares > 12 do
				table.remove(recentShares)
			end
			Net.PushAll("showcase", recentShares)
			Progress.Stat(player, "projectsShared")
			return { code = code }
		end,
	})
	Net.Handle("Project.LoadShared", {
		rate = 0.5,
		burst = 2,
		handler = function(player, payload)
			Check.Table(payload, "load")
			local code = string.upper(Check.String(payload.code, "code", 6, 6))
			if not string.match(code, "^[A-Z0-9]+$") then Net.Fail("Codes are 6 letters/digits") end
			local b = Bench.ForPlayer(player, Check.String(payload.bench, "bench", 64), true)
			local blob = localShares[code]
			local store = Data.Store(SHARE_STORE)
			if not blob and store then
				local ok, res = Data.Retry("load share", function()
					return store:GetAsync(code)
				end)
				if ok then blob = res end
			end
			if typeof(blob) ~= "table" then Net.Fail("No shared project with code " .. code) end
			local problems = apply(b, blob.data, player)
			return { name = blob.name, ownerName = blob.ownerName, problems = problems }
		end,
	})
	Players.PlayerAdded:Connect(function(p)
		task.delay(3, function()
			if p.Parent then Net.Push(p, "showcase", recentShares) end
		end)
	end)
	log:Debug("ready")
end

return PS
