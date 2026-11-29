-- CircuitVerse workstation prefabs. Every bench is a Model tagged "CVBench" with attributes the
-- BenchService reads (BenchId, Kind, Lab, Tier, Sandbox, Fixture, PersonalSlot, Puzzle).
local CollectionService = game:GetService("CollectionService")
local U = require(script.Parent.BuildUtil)
local P = U.Palette

local Benches = {}

local KIND_INFO = {
	breadboard = { title = "Breadboard Station", color = Color3.fromRGB(34, 211, 238) },
	embedded = { title = "Embedded Station", color = Color3.fromRGB(52, 211, 153) },
	pi = { title = "Volta Pi Terminal", color = Color3.fromRGB(74, 222, 128) },
	fpga = { title = "FPGA Workstation", color = Color3.fromRGB(167, 139, 250) },
	logic = { title = "Logic Designer", color = Color3.fromRGB(251, 191, 36) },
	cpu = { title = "CPU Lab Console", color = Color3.fromRGB(244, 114, 182) },
	pcb = { title = "PCB Design Terminal", color = Color3.fromRGB(45, 212, 191) },
	solder = { title = "Soldering Station", color = Color3.fromRGB(251, 146, 60) },
}
Benches.KindInfo = KIND_INFO

local function box(m, name, size, cf, color, material)
	return U.Part(m, { Name = name, Size = size, CF = cf, Color = color, Material = material or Enum.Material.SmoothPlastic })
end

-- cf = position/orientation of the bench centre on the floor; the operator stands at +Z (front).
function Benches.Build(parent: Instance, id: string, kind: string, cf: CFrame, attrs)
	local info = KIND_INFO[kind]
	local m = U.Model(parent, "Bench_" .. id)
	-- table
	local top = box(m, "Top", Vector3.new(10, 0.5, 5), cf * CFrame.new(0, 3.25, 0), P.BenchTop, Enum.Material.Slate)
	box(m, "Edge", Vector3.new(10.2, 0.25, 0.3), cf * CFrame.new(0, 3.4, 2.5), info.color, Enum.Material.Neon).CanCollide = false
	for _, x in ipairs({ -4.6, 4.6 }) do
		for _, z in ipairs({ -2.1, 2.1 }) do
			box(m, "Leg", Vector3.new(0.35, 3, 0.35), cf * CFrame.new(x, 1.5, z), P.Metal, Enum.Material.Metal)
		end
	end
	box(m, "Shelf", Vector3.new(9.2, 0.25, 4), cf * CFrame.new(0, 0.9, 0), P.Metal, Enum.Material.DiamondPlate)
	box(m, "Backboard", Vector3.new(10, 3.6, 0.3), cf * CFrame.new(0, 5.3, -2.35), Color3.fromRGB(34, 36, 46))
	-- pegboard stripe + lamp bar
	box(m, "LampBar", Vector3.new(9.4, 0.25, 0.8), cf * CFrame.new(0, 7.2, -1.9), Color3.fromRGB(240, 244, 255), Enum.Material.Neon).CanCollide = false
	-- monitor with station title
	local screen = box(m, "Screen", Vector3.new(3.4, 2.1, 0.15), cf * CFrame.new(3, 5.1, -2.05), Color3.fromRGB(10, 12, 18))
	U.Label(screen, info.title, {
		sub = attrs.Puzzle and ((attrs.Tier or 0) > 0 and "TASTER · try this lab" or "PUZZLES · 3 stars")
			or attrs.Sandbox and "SANDBOX · free parts"
			or ("Tier " .. (attrs.Tier or 0) .. " · " .. (attrs.Lab or "")),
		stripe = info.color,
		pps = 60,
	})
	local owner = box(m, "OwnerPlate", Vector3.new(3.4, 0.5, 0.12), cf * CFrame.new(3, 3.8, -2.12), Color3.fromRGB(18, 19, 28))
	U.Label(owner, "Free", { font = Enum.Font.Gotham, color = Color3.fromRGB(150, 156, 184), pps = 60 })
	-- kind-specific equipment
	if kind == "breadboard" or kind == "embedded" or kind == "pi" or kind == "fpga" then
		local bb = box(m, "Breadboard", Vector3.new(8, 0.3, 6.2), cf * CFrame.new(-0.8, 3.65, 0.3), Color3.fromRGB(242, 240, 232))
		bb.Size = Vector3.new(8, 0.3, 6.2)
		-- rails and centre channel (visual only, the electrical model lives in CircuitModel)
		for _, z in ipairs({ -2.7, 2.7 }) do
			box(m, "RailRed", Vector3.new(7.6, 0.31, 0.05), bb.CFrame * CFrame.new(0, 0.01, z - 0.18 * math.sign(z)), Color3.fromRGB(220, 38, 38)).CanCollide =
				false
			box(m, "RailBlue", Vector3.new(7.6, 0.31, 0.05), bb.CFrame * CFrame.new(0, 0.01, z + 0.22 * math.sign(z)), Color3.fromRGB(37, 99, 235)).CanCollide =
				false
		end
		box(m, "Channel", Vector3.new(7.8, 0.32, 0.18), bb.CFrame * CFrame.new(0, 0.01, 0), Color3.fromRGB(205, 202, 195)).CanCollide = false
		local holes = Instance.new("Texture")
		holes.Face = Enum.NormalId.Top
		holes.Texture = "rbxasset://textures/ui/GuiImagePlaceholder.png"
		holes.Transparency = 1
		holes.Name = "HoleTexture"
		holes.Parent = bb
		-- bench power supply
		local psu = box(m, "PSU", Vector3.new(2.2, 1.4, 1.8), cf * CFrame.new(-3.6, 4.2, -1.3), Color3.fromRGB(40, 44, 56))
		local psuFace = box(m, "PSUFace", Vector3.new(2, 1.1, 0.05), psu.CFrame * CFrame.new(0, 0, 0.92), Color3.fromRGB(8, 10, 14))
		U.Label(psuFace, "5.00 V", { font = Enum.Font.Code, color = Color3.fromRGB(52, 211, 153), pps = 80 })
		box(m, "Pin_PSU+", Vector3.new(0.25, 0.25, 0.25), psu.CFrame * CFrame.new(0.6, -0.5, 0.95), Color3.fromRGB(220, 38, 38))
		box(m, "Pin_PSU-", Vector3.new(0.25, 0.25, 0.25), psu.CFrame * CFrame.new(0.9, -0.5, 0.95), Color3.fromRGB(20, 20, 20))
		-- multimeter + scope props
		local meter =
			box(m, "Multimeter", Vector3.new(1, 1.6, 0.35), cf * CFrame.new(3.9, 3.85, 1.2) * CFrame.Angles(math.rad(-60), 0, 0), Color3.fromRGB(250, 190, 40))
		local mface = box(m, "MeterFace", Vector3.new(0.8, 0.5, 0.05), meter.CFrame * CFrame.new(0, 0.35, 0.18), Color3.fromRGB(170, 190, 160))
		U.Label(mface, "0.00", { font = Enum.Font.Code, color = Color3.fromRGB(20, 20, 20), bg = Color3.fromRGB(170, 190, 160), pps = 120 })
		local scope = box(m, "Oscilloscope", Vector3.new(2.6, 1.8, 1.6), cf * CFrame.new(-0.6, 5.0, -1.45), Color3.fromRGB(56, 60, 72))
		local sface = box(m, "ScopeFace", Vector3.new(1.5, 1.1, 0.05), scope.CFrame * CFrame.new(-0.4, 0.1, 0.82), Color3.fromRGB(6, 12, 10))
		U.Label(sface, "CH1 ∿", { font = Enum.Font.Code, color = Color3.fromRGB(250, 204, 21), bg = Color3.fromRGB(6, 12, 10), pps = 60 })
		if kind ~= "breadboard" then
			local boardColor = kind == "pi" and Color3.fromRGB(30, 130, 60) or (kind == "fpga" and Color3.fromRGB(110, 40, 160) or Color3.fromRGB(0, 120, 140))
			local dev = box(m, "DevBoard", Vector3.new(2.6, 0.12, 1.9), cf * CFrame.new(3.4, 3.6, -0.3), boardColor)
			box(m, "BoardHeader", Vector3.new(2.2, 0.2, 0.15), dev.CFrame * CFrame.new(0, 0.15, -0.8), Color3.fromRGB(20, 20, 20))
			box(m, "Chip", Vector3.new(0.7, 0.1, 0.7), dev.CFrame * CFrame.new(-0.2, 0.1, 0.1), Color3.fromRGB(25, 25, 28))
			if kind == "fpga" then
				for i = 0, 7 do
					local led = box(
						m,
						"BoardLED" .. i,
						Vector3.new(0.12, 0.08, 0.12),
						dev.CFrame * CFrame.new(-1.0 + i * 0.28, 0.1, 0.75),
						Color3.fromRGB(60, 20, 20),
						Enum.Material.Neon
					)
					led.CanCollide = false
				end
			else
				box(m, "BoardLED", Vector3.new(0.12, 0.08, 0.12), dev.CFrame * CFrame.new(1, 0.1, 0.6), Color3.fromRGB(60, 50, 20), Enum.Material.Neon).CanCollide =
					false
			end
		end
	elseif kind == "solder" then
		local mat = box(m, "SolderMat", Vector3.new(6, 0.08, 3.6), cf * CFrame.new(-0.8, 3.54, 0.3), Color3.fromRGB(40, 110, 130), Enum.Material.Fabric)
		local pcb = box(m, "WorkPCB", Vector3.new(2.6, 0.08, 1.8), mat.CFrame * CFrame.new(0, 0.08, 0), Color3.fromRGB(20, 110, 50))
		pcb.Name = "WorkPCB"
		local station = box(m, "IronStation", Vector3.new(2, 1.2, 1.8), cf * CFrame.new(3.4, 4.1, -0.6), Color3.fromRGB(36, 38, 46))
		local sface = box(m, "StationFace", Vector3.new(1.4, 0.6, 0.05), station.CFrame * CFrame.new(0, 0.1, 0.92), Color3.fromRGB(8, 8, 10))
		U.Label(sface, "350°C", { font = Enum.Font.Code, color = Color3.fromRGB(251, 146, 60), bg = Color3.fromRGB(8, 8, 10), pps = 80 })
		local holder = box(m, "IronHolder", Vector3.new(0.4, 0.9, 0.4), cf * CFrame.new(2.2, 3.95, 0.8), P.Metal, Enum.Material.Metal)
		local iron = U.Part(m, {
			Name = "SolderIron",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(2.2, 0.22, 0.22),
			CF = holder.CFrame * CFrame.new(-0.4, 0.7, -0.2) * CFrame.Angles(0, 0, math.rad(35)),
			Color = Color3.fromRGB(30, 30, 34),
		})
		U.Part(m, {
			Name = "IronTip",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.6, 0.08, 0.08),
			CF = iron.CFrame * CFrame.new(-1.3, 0, 0),
			Color = Color3.fromRGB(190, 190, 195),
			Material = Enum.Material.Metal,
		})
		box(m, "Sponge", Vector3.new(0.9, 0.25, 0.6), cf * CFrame.new(3.6, 3.6, 1.2), Color3.fromRGB(230, 200, 60), Enum.Material.Fabric)
		U.Part(m, {
			Name = "SolderSpool",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.5, 0.9, 0.9),
			CF = cf * CFrame.new(-4, 3.95, 1) * CFrame.Angles(0, 0, math.pi / 2),
			Color = Color3.fromRGB(200, 200, 210),
			Material = Enum.Material.Metal,
		})
		local arm = box(m, "MagnifierArm", Vector3.new(0.2, 3, 0.2), cf * CFrame.new(-3.8, 5, -1.6), P.Metal, Enum.Material.Metal)
		U.Part(m, {
			Name = "Magnifier",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.15, 1.6, 1.6),
			CF = arm.CFrame * CFrame.new(1.5, 1.2, 1.2) * CFrame.Angles(0, 0, math.rad(70)),
			Color = P.Glass,
			Material = Enum.Material.Glass,
			Transparency = 0.5,
		})
		local smoke = Instance.new("ParticleEmitter")
		smoke.Name = "Flux"
		smoke.Enabled = false
		smoke.Rate = 12
		smoke.Lifetime = NumberRange.new(1, 2)
		smoke.Speed = NumberRange.new(0.6, 1.2)
		smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
		smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1) })
		smoke.Color = ColorSequence.new(Color3.fromRGB(230, 230, 230))
		smoke.Parent = pcb
	else
		-- design consoles: keyboard, big screen, small rack
		box(m, "Keyboard", Vector3.new(3, 0.15, 1), cf * CFrame.new(-1, 3.58, 1), Color3.fromRGB(30, 32, 40))
		local big = box(m, "MainScreen", Vector3.new(5.5, 3, 0.2), cf * CFrame.new(-1.6, 5.3, -2), Color3.fromRGB(8, 10, 16))
		local glyph = ({ logic = "A·B + C", cpu = "LDI #3 · OUT · HLT", pcb = "◫ DRC ✓", fpga = "always @(posedge clk)" })[kind] or ""
		U.Label(big, glyph, { font = Enum.Font.Code, color = info.color, bg = Color3.fromRGB(8, 10, 16), pps = 40 })
		if kind == "pcb" then box(m, "Plotter", Vector3.new(2.4, 1, 2), cf * CFrame.new(3.6, 4, 0.8), Color3.fromRGB(220, 222, 228)) end
	end
	-- interaction point
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "OpenPrompt"
	prompt.ActionText = "Open " .. info.title
	prompt.ObjectText = attrs.Puzzle and ((attrs.Tier or 0) > 0 and "Taster bench" or "Puzzle bench")
		or attrs.Sandbox and "Sandbox bench"
		or (attrs.Lab or "Workstation")
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = top
	m.PrimaryPart = top
	m:SetAttribute("BenchId", id)
	m:SetAttribute("Kind", kind)
	for k, v in pairs(attrs) do
		m:SetAttribute(k, v)
	end
	CollectionService:AddTag(m, "CVBench")
	return m
end

return Benches
