-- CircuitVerse KitInstaller (Edit mode): installs the Blender asset kit and dresses the benches with it.
--
-- 1. Get the kit into the place, either way:
--      * upload assets/blender/export/circuitverse_kit.glb as a Model asset and insert it, or
--      * File → Import 3D → circuitverse_kit.glb (Studio's importer, no upload needed for editing).
-- 2. Run, pointing at whatever the import produced:
--      local K = require(game.ServerStorage.CircuitVerseBuilders:Clone().KitInstaller)
--      K.Install(workspace.Scene)   -- Studio names the import "Scene"; files and paints the meshes
--      K.DressBenches()                         -- adds stools, instruments and the soldering iron mesh
-- Both steps are idempotent. Undo with K.Undress().
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local AssetKit = require(ReplicatedStorage:WaitForChild("CircuitVerse").Shared.AssetKit)
local KitColors = require(ReplicatedStorage.CircuitVerse.Shared.KitColors)

local Installer = {}

local DRESS = "KitDressing"

local function findAsset(source: Instance, name: string): Instance?
	if source.Name == name then return source end
	-- prefer the shallowest match: the importer may wrap a MeshPart in a Model of the same name
	local best, bestDepth = nil, math.huge
	for _, d in ipairs(source:GetDescendants()) do
		if d.Name == name and (d:IsA("BasePart") or d:IsA("Model")) then
			local depth, p = 0, d.Parent
			while p and p ~= source do depth += 1 p = p.Parent end
			if depth < bestDepth then best, bestDepth = d, depth end
		end
	end
	return best
end

-- The importer drops the glb's plain base colours, so restore them from KitColors (generated from the
-- glb). Mesh parts are named <Asset>_mesh, <Asset>_mesh2, ... in primitive order.
local function paint(name: string, parts: { BasePart }): number
	local colors = KitColors[name]
	if not colors then return 0 end
	local painted = 0
	for _, p in ipairs(parts) do
		local suffix = p.Name:match("_mesh(%d*)$")
		local entry = suffix and colors[suffix == "" and 1 or tonumber(suffix) :: number]
		if entry then
			p.Color = Color3.fromRGB(entry[1], entry[2], entry[3])
			p.Material = (Enum.Material :: any)[entry[4]]
			painted += 1
		end
	end
	return painted
end
Installer.Paint = paint

-- Copies every kit asset found under `source` into ReplicatedStorage.CircuitVerseAssets.Kit.
-- Returns the installed names, the missing ones and how many parts were coloured.
function Installer.Install(source: Instance)
	assert(source, "Install(source): pass the imported kit model")
	local root = ReplicatedStorage:FindFirstChild(AssetKit.FolderName) or Instance.new("Folder")
	root.Name = AssetKit.FolderName
	root.Parent = ReplicatedStorage
	local kit = root:FindFirstChild("Kit") or Instance.new("Folder")
	kit.Name = "Kit"
	kit.Parent = root
	local installed, missing, painted = {}, {}, 0
	for _, name in ipairs(AssetKit.Names) do
		local found = findAsset(source, name)
		if found then
			local old = kit:FindFirstChild(name)
			if old then old:Destroy() end
			local copy = found:Clone()
			copy.Name = name
			local parts = copy:IsA("BasePart") and { copy } or {}
			for _, d in ipairs(copy:GetDescendants()) do
				if d:IsA("BasePart") then table.insert(parts, d) end
			end
			for _, p in ipairs(parts) do
				p.Anchored = true
				p.CanCollide = false
				p.CastShadow = true
			end
			painted += paint(name, parts)
			if copy:IsA("Model") and not copy.PrimaryPart then
				copy.PrimaryPart = copy:FindFirstChildWhichIsA("BasePart", true)
			end
			copy.Parent = kit
			table.insert(installed, name)
		else
			table.insert(missing, name)
		end
	end
	root:SetAttribute("InstalledAt", os.time())
	return { installed = installed, missing = missing, painted = painted }
end

local function dressFolder(bench: Instance): Folder
	local f = bench:FindFirstChild(DRESS)
	if f then f:Destroy() end
	local nf = Instance.new("Folder")
	nf.Name = DRESS
	nf.Parent = bench
	return nf
end

local function place(name: string, frame: CFrame, length: number, parent: Instance, lift: number?)
	local t = AssetKit.Template(name)
	if not t then return nil end
	local inst = AssetKit.Fit(t, frame, length, lift)
	inst.Parent = parent
	return inst
end

local function hidePart(p: BasePart)
	p.Transparency = 1
	p:SetAttribute("HiddenByKit", true)
	for _, g in ipairs(p:GetDescendants()) do
		if g:IsA("SurfaceGui") then g.Enabled = false end
	end
end

local function hide(model: Instance, names: { string })
	for _, n in ipairs(names) do
		local p = model:FindFirstChild(n, true)
		if p and p:IsA("BasePart") then hidePart(p) end
	end
end

-- Adds kit meshes to every bench (geometry from Benches.luau: top surface at y = 3.5 in the bench
-- frame, operator at +Z). Functional parts (breadboard, prompts, screens) are never replaced.
function Installer.DressBenches()
	assert(AssetKit.Installed(), "Install the kit first")
	local count = 0
	for _, bench in ipairs(CollectionService:GetTagged("CVBench")) do
		local top = bench:FindFirstChild("Top")
		if top and top:IsA("BasePart") then
			-- Benches.luau puts the top at bench frame (0, 3.25, 0)
			local floor = top.CFrame * CFrame.new(0, -3.25, 0)
			local surface = top.CFrame * CFrame.new(0, top.Size.Y / 2, 0)
			local f = dressFolder(bench)
			place("LabStool", floor * CFrame.new(0, 0, 3.8), 1.6, f)
			local kind = bench:GetAttribute("Kind")
			if kind == "breadboard" then
				-- replace the decorative meter box (1 x 1.6, leaning back 60°) in the same slot: base at the
				-- box's bottom, same lean; the kit meter's display faces -Z, the box's face +Z, hence the turn
				local meter = bench:FindFirstChild("Multimeter")
				local face = bench:FindFirstChild("MeterFace")
				if meter and meter:IsA("BasePart") then
					local frame = meter.CFrame * CFrame.new(0, -meter.Size.Y / 2, 0) * CFrame.Angles(0, math.pi, 0)
					if place("Multimeter", frame, meter.Size.X * 0.92, f) then
						hidePart(meter)
						if face and face:IsA("BasePart") then hidePart(face) end
					end
				end
				place("PowerSupply", surface * CFrame.new(4.25, 0, -0.6), 1.4, f)
			elseif kind == "solder" then
				local station = bench:FindFirstChild("IronStation", true)
				if station and station:IsA("BasePart") then
					if place("SolderStation", surface * CFrame.new(3.4, 0, -0.6), 2.0, f) then
						hide(bench, { "IronStation", "StationFace" })
					end
				end
				local iron = bench:FindFirstChild("SolderIron", true)
				if iron and iron:IsA("BasePart") then
					-- iron cylinder axis is its local X; keep the same tilt
					if place("SolderingIron", iron.CFrame * CFrame.new(-0.3, -0.12, 0), 2.8, f) then
						hide(bench, { "SolderIron", "IronTip" })
					end
				end
			end
			count += 1
		end
	end
	return count
end

function Installer.Undress()
	for _, bench in ipairs(CollectionService:GetTagged("CVBench")) do
		local f = bench:FindFirstChild(DRESS)
		if f then f:Destroy() end
		for _, d in ipairs(bench:GetDescendants()) do
			if d:IsA("BasePart") and d:GetAttribute("HiddenByKit") then
				d.Transparency = 0
				d:SetAttribute("HiddenByKit", nil)
				for _, g in ipairs(d:GetDescendants()) do
					if g:IsA("SurfaceGui") then g.Enabled = true end
				end
			end
		end
	end
end

return Installer
