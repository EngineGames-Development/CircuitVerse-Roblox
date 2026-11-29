-- CircuitVerse PlotDeviceService: circuits that do things in the world.
--
-- Every personal workshop bench (PersonalSlot) gets three devices on its plot: a lamp post, a big fan and a
-- gate. They are driven by the world parts in that bench's circuit (Registry: world_lamp / world_fan /
-- world_gate). The server simulates plot circuits itself (a few times a second, only when they contain
-- world parts), so every player in the server sees the same result and nothing a client says is trusted.
-- The fan's spin is animated on clients from the replicated FanSpeed attribute; lamp and gate are set here.
local TweenService = game:GetService("TweenService")
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Registry = require(OW.Shared.ComponentRegistry)
local Model = require(OW.Simulation.CircuitModel)
local Solver = require(OW.Simulation.CircuitSolver)
local Log = require(OW.Shared.Log)

local log = Log.new("PlotDevices")
local PlotDevices = {}

local Bench
local TICK = 0.25
local SIM_STEPS = 8 -- 8 × 5 ms of simulated time per tick: plenty for these resistive loads
local LAMP_ON = Color3.fromRGB(255, 214, 120)
local LAMP_OFF = Color3.fromRGB(70, 70, 78)

local devices = {} -- bench id -> device record
PlotDevices.Devices = devices

local function part(parent: Instance, props): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in pairs(props) do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

-- floor frame of a bench: Benches.luau puts the top at (0, 3.25, 0), operator side at +Z
local function benchFloor(model: Model): CFrame?
	local top = model:FindFirstChild("Top")
	if not (top and top:IsA("BasePart")) then return nil end
	return top.CFrame * CFrame.new(0, -3.25, 0)
end

local function buildDevices(b, folder: Folder)
	local floor = benchFloor(b.model)
	if not floor then return nil end
	local m = Instance.new("Model")
	m.Name = "PlotDevices" .. tostring(b.personalSlot)
	m:SetAttribute("BenchId", b.id)
	m:SetAttribute("Lamp", 0)
	m:SetAttribute("FanSpeed", 0)
	m:SetAttribute("GateOpen", false)
	local dark = Color3.fromRGB(34, 36, 48)
	-- lamp post (left, behind the bench)
	local lampBase = floor * CFrame.new(-6.5, 0, -3.5)
	part(m, { Name = "LampPole", Size = Vector3.new(0.4, 9, 0.4), CFrame = lampBase * CFrame.new(0, 4.5, 0), Color = dark, Material = Enum.Material.Metal })
	part(m, { Name = "LampArm", Size = Vector3.new(0.3, 0.3, 1.6), CFrame = lampBase * CFrame.new(0, 8.8, 0.7), Color = dark, Material = Enum.Material.Metal })
	local bulb = part(m, {
		Name = "LampBulb",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(1.5, 1.5, 1.5),
		CFrame = lampBase * CFrame.new(0, 8.2, 1.4),
		Color = LAMP_OFF,
		Material = Enum.Material.Neon,
		CanCollide = false,
	})
	local light = Instance.new("PointLight")
	light.Name = "LampLight"
	light.Range = 22
	light.Brightness = 0
	light.Color = LAMP_ON
	light.Enabled = false
	light.Parent = bulb
	-- fan (right, behind the bench), facing the operator side
	local fanBase = floor * CFrame.new(6.5, 0, -3.5)
	part(m, { Name = "FanStand", Size = Vector3.new(0.5, 5.4, 0.5), CFrame = fanBase * CFrame.new(0, 2.7, 0), Color = dark, Material = Enum.Material.Metal })
	part(m, { Name = "FanFoot", Size = Vector3.new(2.4, 0.3, 2.4), CFrame = fanBase * CFrame.new(0, 0.15, 0), Color = dark, Material = Enum.Material.Metal })
	local hubCF = fanBase * CFrame.new(0, 5.6, 0.4)
	local rotor = Instance.new("Model")
	rotor.Name = "Rotor"
	local hub = part(rotor, {
		Name = "Hub",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 0.9, 0.9),
		CFrame = hubCF * CFrame.Angles(0, math.pi / 2, 0),
		Color = Color3.fromRGB(125, 211, 252),
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
	})
	for i = 0, 3 do
		local a = i * math.pi / 2
		part(rotor, {
			Name = "Blade" .. i,
			Size = Vector3.new(0.6, 2.2, 0.08),
			CFrame = hubCF * CFrame.Angles(0, 0, a) * CFrame.new(0, 1.3, 0.05) * CFrame.Angles(0, 0.35, 0),
			Color = Color3.fromRGB(226, 232, 240),
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
		})
	end
	rotor.PrimaryPart = hub
	rotor:SetAttribute("Axis", "Z")
	rotor:SetAttribute("BaseCFrame", hubCF)
	rotor.Parent = m
	-- gate (front edge of the plot pad)
	local gateBase = floor * CFrame.new(0, 0, 7)
	for _, sx in ipairs({ -3.2, 3.2 }) do
		part(
			m,
			{ Name = "GatePost", Size = Vector3.new(0.5, 5.2, 0.5), CFrame = gateBase * CFrame.new(sx, 2.6, 0), Color = dark, Material = Enum.Material.Metal }
		)
	end
	part(m, { Name = "GateBeam", Size = Vector3.new(6.9, 0.5, 0.5), CFrame = gateBase * CFrame.new(0, 5.45, 0), Color = dark, Material = Enum.Material.Metal })
	local closedCF = gateBase * CFrame.new(0, 1.9, 0)
	local panel = part(m, {
		Name = "GatePanel",
		Size = Vector3.new(5.8, 3.4, 0.2),
		CFrame = closedCF,
		Color = Color3.fromRGB(167, 139, 250),
		Material = Enum.Material.SmoothPlastic,
		Transparency = 0.15,
		CanCollide = false,
	})
	m.Parent = folder
	return {
		bench = b,
		model = m,
		bulb = bulb,
		light = light,
		panel = panel,
		closedCF = closedCF,
		openCF = closedCF * CFrame.new(0, 3.1, 0),
		solver = nil,
		version = -1,
		lamp = 0,
		fan = 0,
		gate = false,
	}
end

local function hasWorldParts(circuit): boolean
	for _, c in pairs(circuit.comps) do
		local def = Registry.Get(c.type)
		if def and def.world then return true end
	end
	return false
end

-- run the bench's circuit and return lamp level (0..1), fan speed (0..1.5) and whether the gate is lifted
function PlotDevices.Evaluate(rec)
	local b = rec.bench
	if not hasWorldParts(b.circuit) then
		rec.solver = nil
		return 0, 0, false
	end
	if not rec.solver or rec.version ~= b.version then
		-- simulate a private copy: the solver must never mutate the bench's authoritative circuit
		-- (the copy gets its own component ids, so states are read back through the copy)
		rec.copy = Model.Deserialize(Model.Serialize(b.circuit))
		rec.solver = Solver.new()
		rec.solver:SetCircuit(rec.copy)
		rec.version = b.version
	end
	for _ = 1, SIM_STEPS do
		rec.solver:Step(0.005)
	end
	local lamp, fan, gate = 0, 0, false
	for id, c in pairs(rec.copy.comps) do
		local def = Registry.Get(c.type)
		if def and def.world then
			local st = rec.solver:State(id)
			if st and st.on then
				if def.loadKind == "worldLamp" then
					lamp = math.max(lamp, math.clamp(st.level or 0, 0, 1))
				elseif def.loadKind == "worldFan" then
					fan = math.max(fan, st.level or 0)
				elseif def.loadKind == "worldGate" then
					gate = true
				end
			end
		end
	end
	return lamp, fan, gate
end

local function apply(rec, lamp: number, fan: number, gate: boolean)
	if math.abs(lamp - rec.lamp) > 0.02 then
		rec.lamp = lamp
		rec.model:SetAttribute("Lamp", lamp)
		rec.light.Enabled = lamp > 0.02
		TweenService:Create(rec.light, TweenInfo.new(0.3), { Brightness = lamp * 3 }):Play()
		TweenService:Create(rec.bulb, TweenInfo.new(0.3), { Color = LAMP_OFF:Lerp(LAMP_ON, math.clamp(lamp * 1.2, 0, 1)) }):Play()
	end
	if math.abs(fan - rec.fan) > 0.02 then
		rec.fan = fan
		rec.model:SetAttribute("FanSpeed", fan)
	end
	if gate ~= rec.gate then
		rec.gate = gate
		rec.model:SetAttribute("GateOpen", gate)
		TweenService:Create(rec.panel, TweenInfo.new(0.5, Enum.EasingStyle.Quad), { CFrame = gate and rec.openCF or rec.closedCF }):Play()
	end
end

function PlotDevices.Init(services)
	Bench = services.Bench
end

function PlotDevices.Start()
	local folder = workspace:FindFirstChild("PlotDevices") or Instance.new("Folder")
	folder.Name = "PlotDevices"
	folder.Parent = workspace
	local built = 0
	for id, b in pairs(Bench.All()) do
		if b.personalSlot and b.kind == "breadboard" then
			local rec = buildDevices(b, folder)
			if rec then
				devices[id] = rec
				built += 1
			end
		end
	end
	task.spawn(function()
		while true do
			task.wait(TICK)
			for _, rec in pairs(devices) do
				local ok, lamp, fan, gate = pcall(PlotDevices.Evaluate, rec)
				if ok then
					apply(rec, lamp, fan, gate)
				else
					log:Warn("plot %s: %s", tostring(rec.bench.id), tostring(lamp))
					rec.solver = nil
				end
			end
		end
	end)
	log:Debug("%d plots have devices", built)
end

return PlotDevices
