-- CircuitVerse BenchClient: owns the client session for the workstation the player has open.
-- Holds the replicated bench state, runs the local simulation (BenchRunner) at a fixed rate,
-- relays program network messages, and drives 3D effects (LED glow, FPGA LEDs) on the bench model.
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Config = require(OW.Shared.Config)
local Registry = require(OW.Shared.ComponentRegistry)
local Model = require(OW.Simulation.CircuitModel)
local Runner = require(OW.Simulation.BenchRunner)
local FS = require(OW.Simulation.VirtualFS)
local Net = require(OW.Net.Net)
local Signal = require(OW.Shared.Signal)
local State = require(script.Parent.State)

local BenchClient = {}
BenchClient.Opened = Signal.new()
BenchClient.Closed = Signal.new()

local session = nil

-- accepted circuit edits make a sound (BenchClient.Sound is set to Audio.Play by Main)
local OP_SOUNDS = { place = "place", wire = "wire", remove = "remove", unwire = "remove", clear = "remove" }

local function findModel(id: string)
	for _, m in ipairs(CollectionService:GetTagged("CVBench")) do
		if m:GetAttribute("BenchId") == id then return m end
	end
	return nil
end

function BenchClient.Current()
	return session
end

-- parts of an LED body that should light up: the part itself, or every non-metal part of a kit model
local function glowParts(body: Instance): { BasePart }
	if body:IsA("BasePart") then
		local out = { body }
		local dome = body:FindFirstChild("Dome")
		if dome and dome:IsA("BasePart") then table.insert(out, dome) end
		return out
	end
	local out = {}
	for _, d in ipairs(body:GetDescendants()) do
		if d:IsA("BasePart") and d.Material ~= Enum.Material.Metal then table.insert(out, d) end
	end
	return out
end

local function applyCircuit(s, data)
	local circuit = Model.Deserialize(data)
	s.circuit = circuit
	s.runner:SetCircuit(circuit)
	s.Changed:Fire("circuit")
end

function BenchClient.Open(benchId: string)
	if session then BenchClient.Close() end
	local ok, res = Net.Request("Bench.Open", benchId)
	if not ok then
		State.Toast("error", "Can't open workstation", res)
		return nil
	end
	local st = res.state
	local s = {
		id = st.id,
		kind = st.kind,
		role = res.role,
		state = st,
		model = findModel(st.id),
		Changed = Signal.new(),
		Updated = Signal.new(),
	}
	s.circuit = Model.Deserialize(st.circuit)
	s.runner = Runner.new(s.circuit)
	s.runner.fs = FS.Deserialize(st.piFiles)
	s.profile = function()
		return State.Profile
	end
	s.canEdit = res.role ~= "viewer"
	-- send an op; returns ok, result
	s.op = function(op, quiet)
		if not s.canEdit then
			State.Toast("warn", "View only", "This is " .. (s.state.ownerName ~= "" and s.state.ownerName or "someone") .. "'s bench. Ask them to invite you.")
			return false
		end
		local okOp, r = Net.Request("Bench.Op", { bench = s.id, op = op, quiet = quiet })
		if not okOp then
			State.Toast("error", "Not possible", r)
			return false, r
		end
		local sound = OP_SOUNDS[op.k]
		if sound and BenchClient.Sound then BenchClient.Sound(sound) end
		return true, r and r.result
	end
	session = s
	State.OpenBench = s
	BenchClient.Opened:Fire(s)
	return s
end

function BenchClient.Close()
	local s = session
	if not s then return end
	session = nil
	State.OpenBench = nil
	if s.runner then s.runner:StopProgram() end
	task.spawn(Net.Request, "Bench.Close", s.id)
	-- reset 3D glow
	if s.model then
		for _, d in ipairs(s.model:GetDescendants()) do
			if d:IsA("PointLight") and d.Name == "CVGlow" then d:Destroy() end
		end
	end
	BenchClient.Closed:Fire(s)
end

function BenchClient.Init()
	Net.On("bench", function(p)
		local s = session
		if not s or p.id ~= s.id then return end
		if p.full then
			s.state = p.full
			s.role = (p.full.owner == game:GetService("Players").LocalPlayer.UserId) and "owner" or s.role
			applyCircuit(s, p.full.circuit)
			s.Changed:Fire("full")
			return
		end
		if p.circuit then applyCircuit(s, p.circuit) end
		if p.code then
			s.state.code = p.code
			s.Changed:Fire("code")
		end
		if p.graph then
			s.state.graph = p.graph
			s.Changed:Fire("graph")
		end
		if p.pcb ~= nil or p.pcbResult ~= nil then
			s.state.pcb = p.pcb
			s.state.pcbResult = p.pcbResult
			s.Changed:Fire("pcb")
		end
		if p.solder then
			s.state.solder = p.solder
			s.Changed:Fire("solder")
		end
		if p.piFiles then
			s.state.piFiles = p.piFiles
			s.Changed:Fire("pifs")
		end
	end)
	Net.On("netmsg", function(m)
		local s = session
		if s and s.runner then
			local q = s.runner.netIn[m.ch] or {}
			if #q < 50 then table.insert(q, m.msg) end
			s.runner.netIn[m.ch] = q
		end
	end)
	-- fixed-rate simulation loop
	local acc = 0
	local step = 1 / Config.Simulation.TickRate
	RunService.Heartbeat:Connect(function(dt)
		local s = session
		if not s or not s.runner then return end
		acc += math.min(dt, 0.25)
		local did = false
		while acc >= step do
			acc -= step
			local ok, err = pcall(s.runner.Tick, s.runner, step)
			if not ok then warn("[CV] simulation error: " .. tostring(err)) end
			did = true
			-- forward program network sends to the server (rate-limited there)
			if #s.runner.netOut > 0 then
				local out = s.runner.netOut
				s.runner.netOut = {}
				for i = 1, math.min(#out, 4) do
					task.spawn(Net.Request, "Net.Send", out[i])
				end
			end
		end
		if did then s.Updated:Fire() end
	end)
	-- 3D effects at 10 Hz. Each tick is isolated: an error in one effect must not stop every effect for the
	-- rest of the session (it is reported once).
	local fxWarned = false
	task.spawn(function()
		while true do
			task.wait(0.1)
			local okFx, errFx = pcall(function()
				local s = session
				if s and s.model and s.runner then
					local build = s.model:FindFirstChild("Build")
					if build then
						for _, holder in ipairs(build:GetChildren()) do
							local id = holder:GetAttribute("CompId")
							local st = id and s.runner.solver:State(id)
							local def = holder:GetAttribute("CompType") and Registry.Get(holder:GetAttribute("CompType"))
							local body = holder:FindFirstChild("Body")
							if st and def and body and (def.sim == "led" or def.sim == "rgbled") then
								local lvl = st.failed and 0 or math.clamp(st.level or 0, 0, 1)
								local color = def.color
								if def.sim == "rgbled" and st.levels then
									color = Color3.new(math.min(st.levels.R, 1), math.min(st.levels.G, 1), math.min(st.levels.B, 1))
									lvl = math.max(st.levels.R, st.levels.G, st.levels.B)
								end
								-- the body is a Part (procedural) or a Model (Blender kit mesh): glow its non-metal parts
								-- (the legs stay metal) and hang the light on the first of them
								local glass = glowParts(body)
								local lightHost = glass[1]
								if lightHost then
									local light = lightHost:FindFirstChild("CVGlow") or Instance.new("PointLight")
									light.Name = "CVGlow"
									light.Range = 4
									light.Color = color
									light.Brightness = lvl * 3
									light.Enabled = lvl > 0.02
									light.Parent = lightHost
								end
								local material = lvl > 0.05 and Enum.Material.Neon or Enum.Material.Glass
								local tint = st.failed and Color3.fromRGB(40, 30, 30) or color
								for _, p in ipairs(glass) do
									p.Material = material
									p.Color = tint
								end
							elseif st and def and body and def.sim == "load" and def.loadKind == "motor" then
								local shaft = body:FindFirstChild("Shaft")
								if shaft and st.on then
									shaft.CFrame *= CFrame.Angles(st.level * 2 * (st.dir or 1), 0, 0)
								end
							end
						end
					end
					-- FPGA on-board LEDs
					if s.kind == "fpga" then
						for i = 0, 7 do
							local led = s.model:FindFirstChild("BoardLED" .. i, true)
							if led then
								local on = bit32.extract(s.runner.fpgaIO.led, i, 1) == 1
								led.Color = on and Color3.fromRGB(255, 70, 70) or Color3.fromRGB(60, 20, 20)
							end
						end
					end
				end
			end)
			if not okFx and not fxWarned then
				fxWarned = true
				warn("[CV/BenchFX] " .. tostring(errFx))
			end
		end
	end)
end

return BenchClient
