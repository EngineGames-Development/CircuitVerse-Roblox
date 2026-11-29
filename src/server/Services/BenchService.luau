-- CircuitVerse BenchService: server-authoritative state of every workstation in the facility.
--
-- Benches are Models tagged "CVBench" with attributes BenchId, Kind (breadboard | embedded | pi |
-- fpga | logic | cpu | pcb | solder), Lab, Tier, Sandbox and optional Fixture (a board type the lab
-- provides). Ownership rules:
--   * Opening a free bench claims it. Its owner and invited collaborators may edit it.
--   * Anyone else opens it read-only (visiting / watching).
--   * Benches left idle by an absent owner are freed after IDLE_RELEASE seconds.
-- Every edit is an op validated with the shared models (CircuitModel, LogicGraph, PcbModel,
-- SolderModel, VirtualFS). Career benches consume parts from the owner's inventory.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Config = require(OW.Shared.Config)
local Registry = require(OW.Shared.ComponentRegistry)
local Model = require(OW.Simulation.CircuitModel)
local Graph = require(OW.Simulation.LogicGraph)
local Pcb = require(OW.Simulation.PcbModel)
local Solder = require(OW.Simulation.SolderModel)
local FS = require(OW.Simulation.VirtualFS)
local Net = require(OW.Net.Net)
local Check = require(OW.Net.Check)
local Log = require(OW.Shared.Log)
local Visual = require(script.Parent.BenchVisual)

local log = Log.new("Bench")
local BenchService = {}
local benches = {} -- id -> bench
local Data, Progress

local IDLE_RELEASE = 600
local KINDS = { "breadboard", "embedded", "pi", "fpga", "logic", "cpu", "pcb", "solder" }

local function newBench(model: Model)
	local id = model:GetAttribute("BenchId") or HttpService:GenerateGUID(false)
	model:SetAttribute("BenchId", id)
	local kind = model:GetAttribute("Kind") or "breadboard"
	local b = {
		id = id,
		model = model,
		kind = kind,
		lab = model:GetAttribute("Lab") or "Workshop",
		tier = model:GetAttribute("Tier") or 0,
		sandbox = model:GetAttribute("Sandbox") == true,
		fixture = model:GetAttribute("Fixture"),
		personalSlot = model:GetAttribute("PersonalSlot"),
		puzzleBench = model:GetAttribute("Puzzle") == true,
		puzzle = nil, -- PuzzleService: { id, parts = { type = n }, locked = { [comp/wire id] = true } }
		owner = nil,
		collaborators = {},
		viewers = {},
		circuit = Model.New(),
		code = { clite = "", pylite = "", verilite = "", asm = "" },
		graph = Graph.Serialize(Graph.New()),
		piFiles = FS.new():Serialize(),
		pcb = nil,
		pcbResult = nil,
		solder = nil,
		heat = nil,
		lastActive = os.clock(),
		version = 0,
	}
	BenchService.ApplyFixture(b)
	benches[id] = b
	model:SetAttribute("Owner", "")
	return b
end

function BenchService.ApplyFixture(b)
	if b.fixture and Registry.Get(b.fixture) then
		local has = false
		for _, c in pairs(b.circuit.comps) do
			if c.type == b.fixture then has = true end
		end
		if not has then Model.AddComponent(b.circuit, b.fixture, 0, 0, 0) end
	end
end

function BenchService.Get(id: string)
	return benches[id]
end

-- read-only iteration for other services (PlotDeviceService)
function BenchService.All()
	return benches
end

local function role(b, player: Player): string
	if b.owner == player.UserId then return "owner" end
	if b.collaborators[player.UserId] then return "collab" end
	return "viewer"
end
BenchService.Role = role

local function canEdit(b, player: Player): boolean
	local r = role(b, player)
	return r == "owner" or r == "collab"
end

-- Snapshot sent to clients. Solder sessions include server-held state only.
function BenchService.State(b)
	local ownerName = ""
	if b.owner then
		local p = Players:GetPlayerByUserId(b.owner)
		ownerName = p and p.DisplayName or "?"
	end
	local collabs = {}
	for uid in pairs(b.collaborators) do
		table.insert(collabs, uid)
	end
	return {
		id = b.id,
		kind = b.kind,
		lab = b.lab,
		tier = b.tier,
		sandbox = b.sandbox,
		fixture = b.fixture,
		personalSlot = b.personalSlot,
		puzzleBench = b.puzzleBench,
		puzzle = b.puzzle and BenchService.PuzzleView(b.puzzle) or nil,
		owner = b.owner,
		ownerName = ownerName,
		collaborators = collabs,
		version = b.version,
		circuit = Model.Serialize(b.circuit),
		code = b.code,
		graph = b.graph,
		piFiles = b.piFiles,
		pcb = b.pcb and Pcb.Serialize(b.pcb) or nil,
		pcbResult = b.pcbResult,
		solder = b.solder,
	}
end

-- Push one changed field (or the full state) to everyone looking at the bench.
local function broadcast(b, field: string?, except: Player?)
	b.version += 1
	local payload
	if field == "circuit" then
		payload = { id = b.id, version = b.version, circuit = Model.Serialize(b.circuit) }
	elseif field == "code" then
		payload = { id = b.id, version = b.version, code = b.code }
	elseif field == "graph" then
		payload = { id = b.id, version = b.version, graph = b.graph }
	elseif field == "pcb" then
		payload = { id = b.id, version = b.version, pcb = b.pcb and Pcb.Serialize(b.pcb), pcbResult = b.pcbResult }
	elseif field == "solder" then
		payload = { id = b.id, version = b.version, solder = b.solder }
	elseif field == "pifs" then
		payload = { id = b.id, version = b.version, piFiles = b.piFiles }
	else
		payload = { id = b.id, full = BenchService.State(b) }
	end
	for viewer in pairs(b.viewers) do
		if viewer ~= except and viewer.Parent then Net.Push(viewer, "bench", payload) end
	end
	if field == "circuit" or field == nil then
		local ok, err = pcall(Visual.Render, b)
		if not ok then log:Warn("render %s failed: %s", b.id, tostring(err)) end
	end
	b.model:SetAttribute(
		"Owner",
		(function()
			local p = b.owner and Players:GetPlayerByUserId(b.owner)
			return p and p.DisplayName or ""
		end)()
	)
end
BenchService.Broadcast = broadcast

local function inventoryTake(player: Player, b, typeId: string): (boolean, string?)
	if b.sandbox then return true end
	local def = Registry.Get(typeId)
	if def.offboard and typeId == b.fixture then return true end
	local d = Data.Get(player)
	if not d then return false, "Profile not loaded" end
	local tier = Progress.TierOf(d)
	if def.tier > tier then return false, def.name .. " unlocks at Tier " .. def.tier .. " (or use a sandbox bench)" end
	if (d.inventory[typeId] or 0) <= 0 then
		return false, "No " .. def.name .. " left in your inventory. Buy more at the parts counter, or use a sandbox bench."
	end
	d.inventory[typeId] -= 1
	Data.MarkDirty(player)
	return true
end

local function inventoryGive(player: Player, b, typeId: string)
	if b.sandbox then return end
	local def = Registry.Get(typeId)
	if def and def.offboard and typeId == b.fixture then return end
	local d = Data.Get(player)
	if d then
		d.inventory[typeId] = (d.inventory[typeId] or 0) + 1
		Data.MarkDirty(player)
	end
end

local function userError(msg: string): never
	error({ userError = true, msg = msg }, 0)
end

----------------------------------------------------------------- puzzle rules
-- A puzzle bench with a puzzle loaded only allows the puzzle's parts (in its quantities) and never lets the
-- preset's bolted-down pieces be moved, removed or rewired. Interactive inputs on them can still be used.
-- Everything a puzzle needs on its station; starting another board / design (pcbNew, solderNew) or changing the
-- bench supply is what a puzzle fixes, so those are refused.
local PUZZLE_OPS = {
	place = true,
	move = true,
	remove = true,
	wire = true,
	unwire = true,
	prop = true,
	clear = true,
	code = true,
	graph = true,
	pifs = true,
	pcb = true,
	pcbManufacture = true,
	solderPlace = true,
	solderRemove = true,
	solderTemp = true,
	solderClean = true,
	heatStart = true,
	feed = true,
	heatStop = true,
	wick = true,
	inspect = true,
	test = true,
}
local PUZZLE_PROPS = { pressed = true, position = true }

function BenchService.PuzzleView(pz)
	local locked = {}
	for id in pairs(pz.locked) do
		table.insert(locked, id)
	end
	table.sort(locked)
	return { id = pz.id, parts = pz.parts, locked = locked }
end

local function puzzleGuard(b, kind: string, op)
	local pz = b.puzzle
	if not pz then return end
	if not PUZZLE_OPS[kind] then userError("That isn't available during a puzzle") end
	if kind == "place" then
		local typeId = tostring(op.type)
		local limit = pz.parts[typeId]
		if not limit then userError("This puzzle doesn't use that part") end
		local used = 0
		for id, c in pairs(b.circuit.comps) do
			if c.type == typeId and not pz.locked[id] then
				used += 1
			end
		end
		if used >= limit then userError("You've used every one of those this puzzle gives you") end
	elseif kind == "move" or kind == "remove" or kind == "unwire" then
		if pz.locked[tostring(op.id)] then userError("That piece is bolted down for this puzzle") end
	elseif kind == "prop" then
		if pz.locked[tostring(op.id)] and not PUZZLE_PROPS[tostring(op.key)] then userError("That piece is bolted down for this puzzle") end
	elseif kind == "graph" and pz.station == "logic" then
		-- the preset's input / output blocks stay, and only the puzzle's gates (in its quantities) may be added
		Check.Size(op.data, "logic graph", 4000, 5)
		local g = Graph.Deserialize(op.data)
		local wanted, have, counts = {}, {}, {}
		for _, key in ipairs(pz.io or {}) do
			wanted[key] = true
		end
		for _, n in pairs(g.nodes) do
			if Graph.Types[n.type].io then
				local key = n.type .. ":" .. tostring(n.label)
				if not wanted[key] then userError("This puzzle has its own inputs and outputs") end
				have[key] = true
			else
				local limit = pz.parts[n.type]
				if not limit then userError("This puzzle doesn't use " .. n.type .. " blocks") end
				counts[n.type] = (counts[n.type] or 0) + 1
				if counts[n.type] > limit then userError("This puzzle gives you " .. limit .. " × " .. n.type) end
			end
		end
		for key in pairs(wanted) do
			if not have[key] then userError("The puzzle's input and output blocks stay") end
		end
	end
end

-- pieces the player added (parts + wires; gates on a logic puzzle), for the star rating
function BenchService.PuzzlePieces(b): number
	local pz = b.puzzle
	if not pz then return 0 end
	local n = 0
	if pz.station == "logic" then
		for _, node in pairs(Graph.Deserialize(b.graph).nodes) do
			if not Graph.Types[node.type].io then
				n += 1
			end
		end
		return n
	end
	for id in pairs(b.circuit.comps) do
		if not pz.locked[id] then
			n += 1
		end
	end
	for id in pairs(b.circuit.wires) do
		if not pz.locked[id] then
			n += 1
		end
	end
	return n
end

BenchService.PuzzleGuard = puzzleGuard -- exposed for tests

----------------------------------------------------------------- op handlers
local Ops = {}

Ops.place = function(player, b, op)
	local typeId = Check.String(op.type, "component", 40)
	if not Registry.Get(typeId) then userError("Unknown component") end
	local x, y = Check.Int(op.x or 0, "x", 0, 40), Check.Int(op.y or 0, "y", 0, 20)
	local rot = Check.Int(op.rot or 0, "rotation", 0, 3)
	local ok, err = Model.ValidatePlacement(b.circuit, typeId, x, y, rot)
	if not ok then userError(err) end
	local taken, terr = inventoryTake(player, b, typeId)
	if not taken then userError(terr) end
	local comp, aerr = Model.AddComponent(b.circuit, typeId, x, y, rot)
	if not comp then
		inventoryGive(player, b, typeId)
		userError(aerr)
	end
	return "circuit", comp.id
end
Ops.move = function(_player, b, op)
	local id = Check.String(op.id, "id", 12)
	local ok, err = Model.MoveComponent(b.circuit, id, Check.Int(op.x, "x", 0, 40), Check.Int(op.y, "y", 0, 20), Check.Int(op.rot, "rotation", 0, 3))
	if not ok then userError(err) end
	return "circuit"
end
Ops.remove = function(player, b, op)
	local id = Check.String(op.id, "id", 12)
	local comp = b.circuit.comps[id]
	if not comp then userError("Nothing to remove") end
	if b.fixture and comp.type == b.fixture and not b.sandbox then userError("The lab's board is bolted to this bench") end
	Model.RemoveComponent(b.circuit, id)
	inventoryGive(player, b, comp.type)
	return "circuit"
end
Ops.wire = function(_player, b, op)
	local w, err = Model.AddWire(
		b.circuit,
		Check.String(op.a, "wire end", 40),
		Check.String(op.b, "wire end", 40),
		Check.Int(op.color or 1, "colour", 1, #Config.WireColors)
	)
	if not w then userError(err) end
	return "circuit", w.id
end
Ops.unwire = function(_player, b, op)
	if not Model.RemoveWire(b.circuit, Check.String(op.id, "id", 12)) then userError("No such wire") end
	return "circuit"
end
Ops.prop = function(_player, b, op)
	local comp = b.circuit.comps[Check.String(op.id, "id", 12)]
	if not comp then userError("No such component") end
	local ok, err = Model.SetProp(b.circuit, comp, Check.String(op.key, "property", 20), op.value)
	if not ok then userError(err) end
	return "circuit"
end
Ops.bench = function(_player, b, op)
	Model.SetBench(b.circuit, Check.Table(op.settings, "settings"))
	return "circuit"
end
Ops.clear = function(player, b)
	if b.puzzle then
		-- back to the puzzle's start: keep the bolted-down preset
		for id in pairs(b.circuit.comps) do
			if not b.puzzle.locked[id] then Model.RemoveComponent(b.circuit, id) end
		end
		for id in pairs(b.circuit.wires) do
			if not b.puzzle.locked[id] then b.circuit.wires[id] = nil end
		end
		local code = b.puzzle.code
		if code then
			b.code[code.lang] = code.text
			broadcast(b, "code")
		end
		return "circuit"
	end
	for id, c in pairs(b.circuit.comps) do
		if not (b.fixture and c.type == b.fixture) then
			Model.RemoveComponent(b.circuit, id)
			inventoryGive(player, b, c.type)
		end
	end
	b.circuit.wires = {}
	return "circuit"
end
Ops.code = function(_player, b, op)
	local lang = Check.Enum(op.lang, "language", { "clite", "pylite", "verilite", "asm" })
	local limit = lang == "verilite" and Config.Limits.MaxHdlLength or Config.Limits.MaxCodeLength
	b.code[lang] = Check.String(op.text, "code", limit)
	return "code"
end
Ops.graph = function(_player, b, op)
	Check.Size(op.data, "logic graph", 4000, 5)
	b.graph = Graph.Serialize(Graph.Deserialize(op.data))
	return "graph"
end
Ops.pifs = function(_player, b, op)
	Check.Size(op.data, "files", 200, 4)
	b.piFiles = FS.Deserialize(op.data):Serialize()
	return "pifs"
end
-- PCB ---------------------------------------------------------------------------------------
Ops.pcbNew = function(_player, b, op)
	local tpl = op.template
	if tpl ~= nil and not Pcb.Templates[tpl] then userError("Unknown board template") end
	b.pcb = Pcb.New(tpl)
	b.pcbResult = nil
	return "pcb"
end
Ops.pcb = function(_player, b, op)
	Check.Size(op.data, "PCB", 6000, 5)
	local d = Pcb.Deserialize(op.data)
	d.manufactured = false -- only the server's manufacturing step may set this
	if b.pcb and b.pcb.template ~= d.template then userError("Template mismatch") end
	b.pcb = d
	local a = Pcb.Analyze(d)
	b.pcbResult = { template = d.template, unrouted = a.unrouted, drcErrors = a.drcErrors, layers = d.layers, manufactured = false }
	return "pcb"
end
Ops.pcbManufacture = function(player, b, op)
	if not b.pcb then userError("No PCB design") end
	local material = Check.Enum(op.material or "fr4", "material", { "fr4", "aluminium", "flex" })
	local ok, res = Pcb.Manufacture(b.pcb, material ~= "fr4" and material or nil)
	if not ok then userError(res) end
	local cost = math.ceil(res.cost)
	if not b.sandbox then
		local d = Data.Get(player)
		if d.coins < cost then
			b.pcb.manufactured = false
			userError("Manufacturing costs " .. cost .. " coins")
		end
		d.coins -= cost
		local key = "pcb:" .. (b.pcb.template or "custom")
		d.inventory[key] = (d.inventory[key] or 0) + 1
		Data.MarkDirty(player)
		Progress.Sync(player)
	end
	local a = Pcb.Analyze(b.pcb)
	b.pcbResult = { template = b.pcb.template, unrouted = a.unrouted, drcErrors = a.drcErrors, layers = b.pcb.layers, manufactured = true, fab = res }
	Progress.Stat(player, "pcbsMade")
	return "pcb", res
end
-- Soldering ---------------------------------------------------------------------------------
local function settingsAssist(player)
	local d = Data.Get(player)
	return d and d.settings.assist == true
end
Ops.solderNew = function(player, b, op)
	local tpl = Check.String(op.template, "board", 30)
	local s, err
	if tpl == "pcb" then
		if not b.pcb or not b.pcb.manufactured then userError("Manufacture a PCB first (PCB lab)") end
		s, err = Solder.NewSession("pcb_" .. (b.pcb.template or "custom"), settingsAssist(player), Pcb.ToSolderParts(b.pcb))
	else
		s, err = Solder.NewSession(tpl, settingsAssist(player))
	end
	if not s then userError(err) end
	b.solder = s
	b.heat = nil
	return "solder"
end
local function session(b)
	if not b.solder then userError("Pick a board first") end
	return b.solder
end
Ops.solderPlace = function(_player, b, op)
	local ok, err = Solder.Place(session(b), Check.String(op.part, "part", 8), Check.Int(op.rot or 0, "rotation", 0, 3))
	if not ok then userError(err) end
	return "solder"
end
Ops.solderRemove = function(_player, b, op)
	local ok, err = Solder.RemovePart(session(b), Check.String(op.part, "part", 8))
	if not ok then userError(err) end
	return "solder"
end
Ops.solderTemp = function(_player, b, op)
	Solder.SetTemp(session(b), Check.Number(op.temp, "temperature", 150, 500))
	return "solder"
end
Ops.solderClean = function(_player, b)
	Solder.Clean(session(b))
	return "solder"
end
-- The server measures how long the iron is held: clients cannot fake timing.
Ops.heatStart = function(player, b, op)
	local s = session(b)
	local jid = Check.String(op.joint, "joint", 12)
	if not s.joints[jid] then userError("Unknown joint") end
	b.heat = { joint = jid, start = os.clock(), feed = 0, player = player }
	return nil
end
Ops.feed = function(player, b)
	if not b.heat or b.heat.player ~= player then userError("Hold the iron on a joint first") end
	b.heat.feed = math.min(b.heat.feed + Solder.Params.feedStep, Solder.Params.maxFeed)
	return nil, b.heat.feed
end
Ops.heatStop = function(player, b)
	local h = b.heat
	if not h or h.player ~= player then userError("Not soldering") end
	b.heat = nil
	local held = math.clamp(os.clock() - h.start, 0, 15)
	local ok, res = Solder.Solder(session(b), h.joint, held, h.feed)
	if not ok then userError(res) end
	return "solder", { joint = h.joint, heat = held, quality = res.quality, state = res.state }
end
Ops.wick = function(_player, b, op)
	local ok, err = Solder.Wick(session(b), Check.String(op.joint, "joint", 12))
	if not ok then userError(err) end
	return "solder"
end
Ops.inspect = function(_player, b)
	local found = Solder.Inspect(session(b))
	return "solder", found
end
Ops.test = function(player, b)
	local s = session(b)
	local passed, problems = Solder.Test(s)
	if passed then
		Progress.Stat(player, "boardsPassed")
		if s.template == "repair_alarm" then Progress.Stat(player, "repairs") end
	end
	return "solder", { passed = passed, problems = problems, quality = s.quality }
end

----------------------------------------------------------------- lifecycle
function BenchService.Init(services)
	Data = services.Data
	Progress = services.Progression
end

function BenchService.Claim(b, player: Player)
	b.owner = player.UserId
	b.collaborators = {}
	b.lastActive = os.clock()
	broadcast(b, nil)
end

function BenchService.Start()
	for _, m in ipairs(CollectionService:GetTagged("CVBench")) do
		newBench(m)
	end
	CollectionService:GetInstanceAddedSignal("CVBench"):Connect(newBench)

	Net.Handle("Bench.Open", {
		rate = 2,
		handler = function(player, id)
			local b = benches[Check.String(id, "bench", 64)]
			if not b then Net.Fail("Unknown bench") end
			local char = player.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if root and (root.Position - b.model:GetPivot().Position).Magnitude > 40 then Net.Fail("Walk up to the bench first") end
			-- free a stale bench
			if b.owner and (not Players:GetPlayerByUserId(b.owner)) then b.owner = nil end
			if not b.owner and not b.personalSlot then
				-- one claimed public bench per player at a time
				for _, other in pairs(benches) do
					if other ~= b and other.owner == player.UserId and not other.personalSlot then
						other.owner = nil
						broadcast(other, nil)
					end
				end
				BenchService.Claim(b, player)
			end
			b.viewers[player] = true
			return { state = BenchService.State(b), role = role(b, player) }
		end,
	})
	Net.Handle("Bench.Close", {
		rate = 4,
		handler = function(player, id)
			local b = benches[Check.String(id, "bench", 64)]
			if b then b.viewers[player] = nil end
		end,
	})
	Net.Handle("Bench.Release", {
		rate = 2,
		handler = function(player, id)
			local b = benches[Check.String(id, "bench", 64)]
			if b and b.owner == player.UserId and not b.personalSlot then
				b.owner = nil
				b.collaborators = {}
				broadcast(b, nil)
			end
		end,
	})
	Net.Handle("Bench.Invite", {
		rate = 2,
		handler = function(player, payload)
			Check.Table(payload, "invite")
			local b = benches[Check.String(payload.bench, "bench", 64)]
			if not b or b.owner ~= player.UserId then Net.Fail("Only the bench owner can invite") end
			local target = Players:GetPlayerByUserId(Check.Int(payload.userId, "player", 1, 1e12))
			if not target then Net.Fail("That player is not in this server") end
			local count = 0
			for _ in pairs(b.collaborators) do
				count += 1
			end
			if payload.remove then
				b.collaborators[target.UserId] = nil
			else
				if count >= 4 then Net.Fail("A bench can have at most 4 collaborators") end
				b.collaborators[target.UserId] = true
				Net.Push(target, "notify", {
					kind = "info",
					title = player.DisplayName .. " invited you",
					text = "You can now edit their " .. b.kind .. " bench in the " .. b.lab .. ".",
				})
			end
			broadcast(b, nil)
		end,
	})
	Net.Handle("Bench.Op", {
		rate = 15,
		burst = 30,
		handler = function(player, payload)
			Check.Table(payload, "op")
			local b = benches[Check.String(payload.bench, "bench", 64)]
			if not b then Net.Fail("Unknown bench") end
			if not canEdit(b, player) then Net.Fail("This is " .. (BenchService.State(b).ownerName or "someone") .. "'s bench. Ask them for an invite") end
			local op = Check.Table(payload.op, "op")
			local kind = Check.String(op.k, "op", 20)
			local fn = Ops[kind]
			if not fn then Net.Fail("Unknown operation") end
			puzzleGuard(b, kind, op)
			b.lastActive = os.clock()
			local field, extra = fn(player, b, op)
			if role(b, player) == "collab" then Progress.Stat(player, "collabEdits") end
			if field then broadcast(b, field, payload.quiet and player or nil) end
			return { version = b.version, result = extra }
		end,
	})

	-- free benches whose owner left or went idle
	task.spawn(function()
		while true do
			task.wait(30)
			for _, b in pairs(benches) do
				if b.owner and not b.personalSlot then
					local p = Players:GetPlayerByUserId(b.owner)
					if not p or (os.clock() - b.lastActive > IDLE_RELEASE and not b.viewers[p]) then
						b.owner = nil
						b.collaborators = {}
						broadcast(b, nil)
					end
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		for _, b in pairs(benches) do
			b.viewers[player] = nil
			b.collaborators[player.UserId] = nil
			if b.heat and b.heat.player == player then b.heat = nil end
		end
	end)
	log:Info(
		"%d benches registered",
		(function()
			local n = 0
			for _ in pairs(benches) do
				n += 1
			end
			return n
		end)()
	)
end

-- Used by ProjectService / MissionService
function BenchService.ForPlayer(player: Player, id: string, needEdit: boolean)
	local b = benches[id]
	if not b then Net.Fail("Unknown bench") end
	if needEdit and not canEdit(b, player) then Net.Fail("You don't have edit access to this bench") end
	return b
end

function BenchService.MissionState(b)
	return {
		circuit = Model.Serialize(b.circuit),
		code = b.code,
		graph = b.graph,
		piFiles = b.piFiles,
		pcbResult = b.pcbResult,
		solder = b.solder and Solder.Summary(b.solder) or nil,
	}
end

BenchService.Kinds = KINDS
return BenchService
