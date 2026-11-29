-- CircuitVerse facility builder. Run from Studio (Edit mode):
--   require(game.ServerStorage.CircuitVerseBuilders.World).Build()
-- Rebuilds Workspace.Environment / Labs / Workstations / InteractiveObjects / NPCs from scratch.
-- Layout (top view, +Z = south/entrance):
--        [ Research Lab T8 ]
--   [Computer T4][Embedded T3][Digital T5]
--   [Analog  T2 ][Collab Hall][ FPGA   T6]
--   [Solder  T1 ][ Workshop T0][ PCB   T7]
--             [ Reception / Entrance ]
local Lighting = game:GetService("Lighting")
local U = require(script.Parent.BuildUtil)
local Benches = require(script.Parent.Benches)
local P = U.Palette

local World = {}

local ROOM_W, ROOM_D = 70, 60
local LABS = {
	{ id = "Workshop", title = "Main Workshop", tier = 0, cx = 0, cz = 55, color = Color3.fromRGB(34, 211, 238), doors = { S = 16, N = 14, W = 12, E = 12 } },
	{ id = "SolderingLab", title = "Soldering Lab", tier = 1, cx = -72, cz = 55, color = Color3.fromRGB(251, 146, 60), doors = { E = 12 } },
	{ id = "AnalogLab", title = "Analog Electronics Lab", tier = 2, cx = -72, cz = -7, color = Color3.fromRGB(250, 204, 21), doors = { E = 12 } },
	{
		id = "EmbeddedLab",
		title = "Embedded Systems Lab",
		tier = 3,
		cx = 0,
		cz = -69,
		color = Color3.fromRGB(52, 211, 153),
		doors = { S = 14, N = 12, W = 12, E = 12 },
	},
	{ id = "ComputerLab", title = "Computer Lab", tier = 4, cx = -72, cz = -69, color = Color3.fromRGB(74, 222, 128), doors = { E = 12 } },
	{ id = "DigitalLab", title = "Digital Logic & CPU Lab", tier = 5, cx = 72, cz = -69, color = Color3.fromRGB(244, 114, 182), doors = { W = 12 } },
	{ id = "FPGALab", title = "FPGA Lab", tier = 6, cx = 72, cz = -7, color = Color3.fromRGB(167, 139, 250), doors = { W = 12 } },
	{ id = "PCBLab", title = "PCB Engineering Lab", tier = 7, cx = 72, cz = 55, color = Color3.fromRGB(45, 212, 191), doors = { W = 12 } },
	{
		id = "CollabHall",
		title = "Collaboration Hall",
		tier = 0,
		cx = 0,
		cz = -7,
		color = Color3.fromRGB(139, 92, 246),
		doors = { S = 14, N = 14, W = 12, E = 12 },
	},
	{ id = "ResearchLab", title = "Research Lab", tier = 8, cx = 0, cz = -131, color = Color3.fromRGB(248, 113, 113), doors = { S = 12 } },
}

local function lighting()
	-- Lighting.Technology cannot be set from scripts; set it to Future in the Properties panel
	-- (documented in docs/development/SETUP.md). Everything else below is scriptable.
	pcall(function()
		(Lighting :: any).Technology = Enum.Technology.Future
	end)
	Lighting.Ambient = Color3.fromRGB(40, 42, 52)
	Lighting.OutdoorAmbient = Color3.fromRGB(90, 95, 110)
	Lighting.Brightness = 2
	Lighting.ClockTime = 17.6
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.7
	Lighting.GlobalShadows = true
	for _, c in ipairs(Lighting:GetChildren()) do
		if c:IsA("PostEffect") or c:IsA("Atmosphere") or c:IsA("Sky") then c:Destroy() end
	end
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Contrast = 0.08
	cc.Saturation = 0.05
	cc.TintColor = Color3.fromRGB(246, 244, 255)
	cc.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.35
	bloom.Size = 22
	bloom.Threshold = 1.6
	bloom.Parent = Lighting
	local atm = Instance.new("Atmosphere")
	atm.Density = 0.25
	atm.Haze = 1.2
	atm.Color = Color3.fromRGB(180, 170, 220)
	atm.Decay = Color3.fromRGB(80, 70, 120)
	atm.Parent = Lighting
end

local function spawnAndReception(env)
	local m = U.Model(env, "Reception")
	U.Part(
		m,
		{ Name = "Plaza", Size = Vector3.new(120, 1, 60), CF = CFrame.new(0, -0.5, 115), Color = Color3.fromRGB(60, 62, 72), Material = Enum.Material.Concrete }
	)
	U.Part(
		m,
		{ Name = "Lawn", Size = Vector3.new(400, 1, 300), CF = CFrame.new(0, -1.1, 60), Color = Color3.fromRGB(58, 92, 60), Material = Enum.Material.Grass }
	)
	for _, z in ipairs({ 100, 130 }) do
		U.Part(m, { Name = "Path", Size = Vector3.new(18, 1.1, 2), CF = CFrame.new(0, -0.45, z), Color = P.Accent, Material = Enum.Material.Neon })
	end
	local desk = U.Part(m, { Name = "ReceptionDesk", Size = Vector3.new(16, 3.4, 3), CF = CFrame.new(-20, 1.7, 100), Color = Color3.fromRGB(240, 240, 245) })
	U.Part(
		m,
		{ Name = "DeskTop", Size = Vector3.new(16.4, 0.3, 3.4), CF = desk.CFrame * CFrame.new(0, 1.85, 0), Color = P.BenchTop, Material = Enum.Material.Slate }
	)
	U.Part(m, {
		Name = "DeskGlow",
		Size = Vector3.new(16, 0.2, 0.2),
		CF = desk.CFrame * CFrame.new(0, -1.4, 1.6),
		Color = P.Accent,
		Material = Enum.Material.Neon,
		CanCollide = false,
	})
	local wall = U.Part(m, { Name = "LogoWall", Size = Vector3.new(44, 14, 1), CF = CFrame.new(0, 7, 86.5), Color = Color3.fromRGB(16, 17, 26) })
	U.Label(wall, "CircuitVerse", { sub = "ELECTRONICS LAB · BUILD · PROGRAM · SOLDER · SYNTHESIZE", stripe = P.Accent, pps = 20 })
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "MainSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(10, 1, 10)
	spawn.CFrame = CFrame.new(0, 0.05, 118)
	spawn.Color = Color3.fromRGB(60, 62, 72)
	spawn.Material = Enum.Material.SmoothPlastic
	spawn.Transparency = 0
	spawn.TopSurface = Enum.SurfaceType.Smooth
	spawn.Duration = 0
	spawn.Neutral = true
	spawn.Parent = m
	local ring = U.Part(m, {
		Name = "SpawnRing",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.2, 12, 12),
		CF = CFrame.new(0, 0.1, 118) * CFrame.Angles(0, 0, math.pi / 2),
		Color = P.Accent2,
		Material = Enum.Material.Neon,
		CanCollide = false,
		Transparency = 0.4,
	})
	ring.Name = "SpawnRing"
	-- tutorial terminal
	local term = U.Part(m, { Name = "TutorialTerminal", Size = Vector3.new(3, 5, 1.2), CF = CFrame.new(18, 2.5, 100), Color = Color3.fromRGB(30, 32, 42) })
	local face = U.Part(
		m,
		{ Name = "TutorialScreen", Size = Vector3.new(2.6, 2.4, 0.1), CF = term.CFrame * CFrame.new(0, 0.9, 0.65), Color = Color3.fromRGB(8, 10, 16) }
	)
	U.Label(face, "TUTORIALS", { sub = "Learn at your own pace", stripe = P.Accent2, pps = 60 })
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TutorialPrompt"
	prompt.ActionText = "Open learning paths"
	prompt.ObjectText = "Tutorial Terminal"
	prompt.MaxActivationDistance = 9
	prompt.Parent = term
	game:GetService("CollectionService"):AddTag(term, "CVTutorial")
	return m
end

local function labRoom(labsFolder, lab)
	local m = U.Room(
		labsFolder,
		lab.id,
		lab.cx,
		lab.cz,
		ROOM_W,
		ROOM_D,
		{ doors = lab.doors, accent = lab.color, floor = lab.id == "Workshop" and Color3.fromRGB(46, 48, 58) or P.FloorLab }
	)
	m:SetAttribute("Tier", lab.tier)
	m:SetAttribute("Title", lab.title)
	-- floor accent stripe
	U.Part(m, {
		Name = "FloorStripe",
		Size = Vector3.new(ROOM_W - 6, 0.06, 0.6),
		CF = CFrame.new(lab.cx, 0.03, lab.cz + ROOM_D / 2 - 4),
		Color = lab.color,
		Material = Enum.Material.Neon,
		CanCollide = false,
	})
	-- sign above main door(s)
	for side, _ in pairs(lab.doors) do
		local cf
		if side == "S" then
			cf = CFrame.new(lab.cx, 15, lab.cz + ROOM_D / 2 + 0.7)
		elseif side == "N" then
			cf = CFrame.new(lab.cx, 15, lab.cz - ROOM_D / 2 - 0.7) * CFrame.Angles(0, math.pi, 0)
		elseif side == "E" then
			cf = CFrame.new(lab.cx + ROOM_W / 2 + 0.7, 15, lab.cz) * CFrame.Angles(0, math.pi / 2, 0)
		else
			cf = CFrame.new(lab.cx - ROOM_W / 2 - 0.7, 15, lab.cz) * CFrame.Angles(0, -math.pi / 2, 0)
		end
		U.Sign(m, lab.title, lab.tier > 0 and ("TIER " .. lab.tier) or "ALL ENGINEERS", cf, Vector2.new(20, 4), lab.color)
		-- tier gate: every lab is open to try (gate rewards, not access). The glass marks the lab's tier and never
		-- blocks; the client fades it once the player has the rank and greets early visitors.
		if lab.tier > 0 and lab.id ~= "CollabHall" then
			local doorCF = cf * CFrame.new(0, -9, side == "S" and 0.2 or 0.2)
			local door = U.Part(m, {
				Name = "TierDoor",
				Size = Vector3.new(lab.doors[side] - 0.4, 12, 0.4),
				CF = doorCF,
				Color = P.Glass,
				Material = Enum.Material.Glass,
				Transparency = 0.55,
				CanCollide = false,
			})
			door:SetAttribute("RequiredTier", lab.tier)
			door:SetAttribute("LabTitle", lab.title)
			game:GetService("CollectionService"):AddTag(door, "CVTierDoor")
			U.Label(door, "TIER " .. lab.tier, { sub = "Walk in and try · rewards at Tier " .. lab.tier, bgT = 1, color = lab.color, pps = 20, light = 0 })
		end
	end
	return m
end

-- Place a row of benches along the north wall and a second row in the middle of a room.
local function benchGrid(parent, lab, kind, count, attrsFn)
	local made = 0
	local rows = { { z = lab.cz - ROOM_D / 2 + 6, rot = 0 }, { z = lab.cz + 4, rot = 0 } }
	local perRow = math.ceil(count / 2)
	for _, row in ipairs(rows) do
		for i = 1, perRow do
			made += 1
			if made > count then return end
			local x = lab.cx - (perRow - 1) * 7 + (i - 1) * 14
			local attrs = attrsFn(made)
			attrs.Lab = lab.title
			attrs.Tier = attrs.Tier or lab.tier
			local k = attrs.KindOverride or kind
			attrs.KindOverride = nil
			Benches.Build(parent, lab.id .. "_" .. made, k, CFrame.new(x, 0, row.z), attrs)
		end
	end
end

local function props(env, lab)
	local m = U.Model(env, lab.id .. "_Props")
	-- shelving with parts bins along the south wall
	for i = -1, 1 do
		-- the middle shelf would stand in a south doorway
		if i == 0 and lab.doors.S then continue end
		local x = lab.cx + i * 20
		local z = lab.cz + ROOM_D / 2 - 2.2
		local shelf = U.Part(m, {
			Name = "Shelf",
			Size = Vector3.new(12, 8, 2),
			CF = CFrame.new(x, 4, z),
			Color = Color3.fromRGB(70, 74, 88),
			Material = Enum.Material.Metal,
			Transparency = 0,
		})
		for row = 0, 2 do
			for col = 0, 5 do
				local c = ({ Color3.fromRGB(220, 60, 60), Color3.fromRGB(240, 200, 40), Color3.fromRGB(40, 140, 220), Color3.fromRGB(60, 180, 90) })[(row + col) % 4 + 1]
				U.Part(m, {
					Name = "Bin",
					Size = Vector3.new(1.7, 1.4, 1.6),
					CF = shelf.CFrame * CFrame.new(-5 + col * 2, -2.5 + row * 2.6, -0.3),
					Color = c,
					CanCollide = false,
				})
			end
		end
		if lab.id == "ResearchLab" and i ~= 0 then continue end
	end
	-- wall poster
	local poster = U.Part(m, {
		Name = "Poster",
		Size = Vector3.new(8, 5, 0.1),
		CF = CFrame.new(lab.cx + ROOM_W / 2 - 0.6, 8, lab.cz + 16) * CFrame.Angles(0, -math.pi / 2, 0),
		Color = Color3.fromRGB(18, 19, 28),
	})
	local facts = {
		Workshop = { "V = I · R", "Power P = V · I" },
		SolderingLab = { "350 °C · 2 s", "Heat the pad, not the solder" },
		AnalogLab = { "τ = R · C", "Gain = 1 + Rf / Rg" },
		EmbeddedLab = { "setup() then loop()", "PWM: analogWrite(pin, 0–255)" },
		ComputerLab = { "$ python blink.py", "GPIO17 → LED" },
		DigitalLab = { "A ⊕ B", "OHM-8: LDI · ADD · OUT · HLT" },
		FPGALab = { "always @(posedge clk)", "q <= q + 1;" },
		PCBLab = { "DRC: 0 errors", "Route power first" },
		CollabHall = { "Build together", "Invite friends to your bench" },
		ResearchLab = { "Combine everything", "Multi-board systems" },
	}
	local f = facts[lab.id] or { lab.title, "" }
	U.Label(poster, f[1], { sub = f[2], stripe = lab.color, pps = 30 })
	-- potted plants for warmth
	for _, off in ipairs({ { -ROOM_W / 2 + 3, ROOM_D / 2 - 6 }, { ROOM_W / 2 - 3, -ROOM_D / 2 + 3 } }) do
		local pot = U.Part(m, {
			Name = "Pot",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(2, 2, 2),
			CF = CFrame.new(lab.cx + off[1], 1, lab.cz + off[2]) * CFrame.Angles(0, 0, math.pi / 2),
			Color = Color3.fromRGB(60, 60, 70),
		})
		U.Part(m, {
			Name = "Leaves",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(3.4, 3.4, 3.4),
			CF = pot.CFrame * CFrame.new(2, 0, 0),
			Color = Color3.fromRGB(60, 140, 70),
			Material = Enum.Material.Grass,
			CanCollide = false,
		})
	end
	return m
end

local function interactive(io, name, cf, size, color, label, sub, tag, action)
	local p = U.Part(io, { Name = name, Size = size, CF = cf, Color = Color3.fromRGB(30, 32, 42) })
	local face = U.Part(io, {
		Name = name .. "Screen",
		Size = Vector3.new(size.X - 0.4, size.Y * 0.45, 0.1),
		CF = p.CFrame * CFrame.new(0, size.Y * 0.2, size.Z / 2 + 0.06),
		Color = Color3.fromRGB(8, 10, 16),
	})
	U.Label(face, label, { sub = sub, stripe = color, pps = 50 })
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = label
	prompt.MaxActivationDistance = 9
	prompt.Parent = p
	game:GetService("CollectionService"):AddTag(p, tag)
	return p
end

-- Puzzle Arcade on the entrance plaza: four sandbox breadboard benches for the short puzzles (Content/Puzzles).
-- Safe to run on its own on a built world: World.BuildPuzzleArcade() replaces only the arcade.
local ARCADE = { cx = 40, cz = 114, color = Color3.fromRGB(250, 204, 21) }
function World.BuildPuzzleArcade()
	local env = workspace:FindFirstChild("Environment") or U.Folder(workspace, "Environment")
	local stations = workspace:FindFirstChild("Workstations") or U.Folder(workspace, "Workstations")
	local old = env:FindFirstChild("PuzzleArcade")
	if old then old:Destroy() end
	for i = 1, 4 do
		local b = stations:FindFirstChild("Bench_Puzzle" .. i)
		if b then b:Destroy() end
	end
	local m = U.Model(env, "PuzzleArcade")
	local cx, cz = ARCADE.cx, ARCADE.cz
	U.Part(m, {
		Name = "ArcadeFloor",
		Size = Vector3.new(34, 0.1, 34),
		CF = CFrame.new(cx, 0.02, cz),
		Color = Color3.fromRGB(40, 38, 56),
		Material = Enum.Material.Fabric,
		CanCollide = false,
	})
	for _, e in ipairs({ { 0, -17, 34, 0.4 }, { 0, 17, 34, 0.4 }, { -17, 0, 0.4, 34 }, { 17, 0, 0.4, 34 } }) do
		U.Part(m, {
			Name = "ArcadeEdge",
			Size = Vector3.new(e[3], 0.12, e[4]),
			CF = CFrame.new(cx + e[1], 0.04, cz + e[2]),
			Color = ARCADE.color,
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
	end
	for _, sx in ipairs({ -15, 15 }) do
		U.Part(m, { Name = "ArchPost", Size = Vector3.new(1, 12, 1), CF = CFrame.new(cx + sx, 6, cz - 15), Color = Color3.fromRGB(30, 32, 42) })
	end
	local sign = U.Part(m, { Name = "ArcadeSign", Size = Vector3.new(31, 3.2, 0.6), CF = CFrame.new(cx, 11, cz - 15), Color = Color3.fromRGB(16, 17, 26) })
	U.Label(sign, "PUZZLE ARCADE", { sub = "Quick circuit puzzles · earn 3 stars", stripe = ARCADE.color, pps = 24 })
	-- today's challenge (PuzzleService fills in the puzzle), facing the spawn on the arcade's west edge
	local daily = U.Part(m, {
		Name = "DailySign",
		Size = Vector3.new(10, 4.6, 0.4),
		CF = CFrame.new(cx - 18, 4.2, cz) * CFrame.Angles(0, -math.pi / 2, 0),
		Color = Color3.fromRGB(16, 17, 26),
	})
	local gui = U.Label(daily, "TODAY'S CHALLENGE", { sub = "…", stripe = ARCADE.color, pps = 30, subColor = ARCADE.color })
	local labels = {}
	for _, d in ipairs(gui:GetDescendants()) do
		if d:IsA("TextLabel") then table.insert(labels, d) end
	end
	if labels[1] then labels[1].Name = "Title" end
	if labels[2] then labels[2].Name = "Sub" end
	U.Part(m, { Name = "DailyPost", Size = Vector3.new(0.5, 2, 0.5), CF = CFrame.new(cx - 18, 1, cz), Color = Color3.fromRGB(30, 32, 42) })
	local n = 0
	for _, row in ipairs({ -6, 10 }) do
		for _, col in ipairs({ -7, 7 }) do
			n += 1
			Benches.Build(
				stations,
				"Puzzle" .. n,
				"breadboard",
				CFrame.new(cx + col, 0, cz + row),
				{ Sandbox = true, Puzzle = true, Lab = "Puzzle Arcade", Tier = 0 }
			)
		end
	end
	return m
end

-- A taster puzzle bench at the front of each lab that has taster puzzles (Content/Puzzles, by lab title), so
-- players can try the lab before they have its rank. Safe to run on a built world: replaces only the tasters.
local TASTERS = {
	SolderingLab = { kind = "solder", dx = -20 }, -- the soldering technician NPC stands front right
	AnalogLab = { kind = "breadboard" },
	EmbeddedLab = { kind = "embedded", fixture = "board_uno" },
	ComputerLab = { kind = "pi", fixture = "board_pi" },
	DigitalLab = { kind = "logic" },
	FPGALab = { kind = "fpga", fixture = "board_fpga" },
	PCBLab = { kind = "pcb" },
	ResearchLab = { kind = "embedded", fixture = "board_uno" },
}
function World.BuildTasters()
	local stations = workspace:FindFirstChild("Workstations") or U.Folder(workspace, "Workstations")
	local made = 0
	for _, lab in ipairs(LABS) do
		local t = TASTERS[lab.id]
		local old = stations:FindFirstChild("Bench_Taster_" .. lab.id)
		if old then old:Destroy() end
		if t then
			Benches.Build(
				stations,
				"Taster_" .. lab.id,
				t.kind,
				CFrame.new(lab.cx + (t.dx or 20), 0, lab.cz + 18), -- front right (by default), clear of the doorways
				{ Sandbox = true, Puzzle = true, Lab = lab.title, Tier = lab.tier, Fixture = t.fixture }
			)
			made += 1
		end
	end
	return made
end

function World.Build()
	lighting()
	local env = U.Folder(workspace, "Environment")
	local labs = U.Folder(workspace, "Labs")
	local stations = U.Folder(workspace, "Workstations")
	local io = U.Folder(workspace, "InteractiveObjects")
	U.Folder(workspace, "NPCs")
	for _, n in ipairs({ "Baseplate", "SpawnLocation" }) do
		local x = workspace:FindFirstChild(n)
		if x then x:Destroy() end
	end
	spawnAndReception(env)
	U.Part(env, { Name = "BaseFloor", Size = Vector3.new(220, 1, 260), CF = CFrame.new(0, -0.55, -35), Color = P.Floor, Material = Enum.Material.Concrete })
	task.wait()
	for _, lab in ipairs(LABS) do
		labRoom(labs, lab)
		props(env, lab)
		task.wait()
	end
	-- corridors between the research lab and the computer lab
	U.Part(env, { Name = "NorthCorridor", Size = Vector3.new(16, 1, 6), CF = CFrame.new(0, -0.5, -100.5), Color = P.Floor, Material = Enum.Material.Concrete })
	-- workstations ---------------------------------------------------------------------------
	local byId = {}
	for _, lab in ipairs(LABS) do
		byId[lab.id] = lab
	end
	benchGrid(stations, byId.Workshop, "breadboard", 6, function(i)
		return { Sandbox = i > 4 }
	end)
	benchGrid(stations, byId.SolderingLab, "solder", 4, function()
		return {}
	end)
	benchGrid(stations, byId.AnalogLab, "breadboard", 4, function(i)
		return { Sandbox = i == 4 }
	end)
	benchGrid(stations, byId.EmbeddedLab, "embedded", 4, function(i)
		return { Fixture = i == 4 and "board_s3" or "board_uno", Sandbox = i == 4 }
	end)
	benchGrid(stations, byId.ComputerLab, "pi", 4, function()
		return { Fixture = "board_pi" }
	end)
	benchGrid(stations, byId.DigitalLab, "logic", 4, function(i)
		return { KindOverride = i > 2 and "cpu" or nil }
	end)
	benchGrid(stations, byId.FPGALab, "fpga", 4, function()
		return { Fixture = "board_fpga" }
	end)
	benchGrid(stations, byId.PCBLab, "pcb", 4, function(i)
		return { KindOverride = i == 4 and "solder" or nil }
	end)
	benchGrid(stations, byId.ResearchLab, "embedded", 4, function(i)
		local kinds = { { "embedded", "board_s3" }, { "pi", "board_pi" }, { "fpga", "board_fpga" }, { "cpu", nil } }
		return { KindOverride = kinds[i][1], Fixture = kinds[i][2], Sandbox = true }
	end)
	task.wait()
	-- personal workshop plots in the collaboration hall
	local hall = byId.CollabHall
	for slot = 1, 6 do
		local col = (slot - 1) % 3
		local row = math.floor((slot - 1) / 3)
		local x = hall.cx - 20 + col * 20
		local z = hall.cz - 16 + row * 22
		Benches.Build(
			stations,
			"Plot" .. slot,
			"breadboard",
			CFrame.new(x, 0, z),
			{ Sandbox = true, PersonalSlot = slot, Lab = "Collaboration Hall", Tier = 0 }
		)
		local sign = U.Part(env, {
			Name = "Plot" .. slot .. "Sign",
			Size = Vector3.new(8, 1.4, 0.2),
			CF = CFrame.new(x, 9.2, z - 2.6),
			Color = Color3.fromRGB(18, 19, 28),
			CanCollide = false,
		})
		U.Label(sign, "Workshop " .. slot .. " · free", { stripe = hall.color, pps = 40 })
		U.Part(env, {
			Name = "PlotPad",
			Size = Vector3.new(16, 0.08, 12),
			CF = CFrame.new(x, 0.04, z + 1),
			Color = Color3.fromRGB(52, 48, 78),
			Material = Enum.Material.Fabric,
			CanCollide = false,
		})
	end
	World.BuildPuzzleArcade()
	World.BuildTasters()
	-- showcase pedestals + leaderboard wall
	for i = 1, 4 do
		local ped = U.Part(env, {
			Name = "ShowcasePedestal" .. i,
			Size = Vector3.new(4, 3, 4),
			CF = CFrame.new(hall.cx - 27, 1.5, hall.cz - 22 + i * 9),
			Color = Color3.fromRGB(26, 27, 36),
		})
		U.Part(env, {
			Name = "PedestalGlow",
			Size = Vector3.new(4.2, 0.2, 4.2),
			CF = ped.CFrame * CFrame.new(0, 1.6, 0),
			Color = hall.color,
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
	end
	local board = U.Part(io, {
		Name = "LeaderboardWall",
		Size = Vector3.new(16, 9, 0.5),
		CF = CFrame.new(hall.cx + ROOM_W / 2 - 0.8, 6.5, hall.cz) * CFrame.Angles(0, -math.pi / 2, 0),
		Color = Color3.fromRGB(14, 15, 22),
	})
	U.Label(board, "TOP ENGINEERS", { sub = "Weekly challenge · global XP", stripe = hall.color, pps = 20 })
	game:GetService("CollectionService"):AddTag(board, "CVLeaderboard")
	-- interactive terminals in the main workshop
	local w = byId.Workshop
	interactive(
		io,
		"MissionBoard",
		CFrame.new(w.cx - 26, 3.5, w.cz + 22),
		Vector3.new(6, 7, 1),
		P.Accent2,
		"MISSIONS",
		"Contracts & challenges",
		"CVMissionBoard",
		"Open mission board"
	)
	interactive(
		io,
		"PartsCounter",
		CFrame.new(w.cx + 26, 3.5, w.cz + 22),
		Vector3.new(6, 7, 1),
		Color3.fromRGB(52, 211, 153),
		"PARTS COUNTER",
		"Components · tools · upgrades",
		"CVShop",
		"Open shop"
	)
	interactive(
		io,
		"ProjectTerminal",
		CFrame.new(w.cx - 12, 3.5, w.cz + 26),
		Vector3.new(4, 7, 1),
		P.Accent,
		"PROJECTS",
		"Save · load · share",
		"CVProjects",
		"Open projects"
	)
	interactive(
		io,
		"ToolCabinet",
		CFrame.new(w.cx + 12, 3.5, w.cz + 26),
		Vector3.new(4, 7, 1),
		Color3.fromRGB(251, 191, 36),
		"TOOL CABINET",
		"Equip tool skins",
		"CVTools",
		"Open tool cabinet"
	)
	interactive(
		io,
		"SkillBoard",
		CFrame.new(hall.cx + 20, 3.5, hall.cz + 26),
		Vector3.new(5, 7, 1),
		hall.color,
		"CAREER",
		"Ranks · skills · achievements",
		"CVCareer",
		"View career"
	)
	return "built"
end

return World
