--!strict
-- CircuitVerse AssetKit: looks up meshes from the Blender kit (tools/blender/build_assets.py) and fits them
-- to a footprint. The kit lives in ReplicatedStorage.CircuitVerseAssets.Kit, outside the Rojo-managed
-- CircuitVerse root (Rojo removes children it doesn't know about). KitInstaller fills it.
--
-- Fitting is orientation-agnostic: the template's longest horizontal bounding-box axis is turned onto
-- the target frame's X axis and scaled uniformly to the requested length, with its base on the surface.
-- That way it doesn't matter which forward axis the importer chose. If the kit isn't installed, every
-- lookup returns nil and callers keep their procedural fallback.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AssetKit = {}

AssetKit.FolderName = "CircuitVerseAssets"

-- Every asset the kit build script produces.
AssetKit.Names = {
	"Resistor",
	"LED",
	"CapacitorElectrolytic",
	"ChipDIP14",
	"TactileButton",
	"Breadboard",
	"VoltaUno",
	"VoltaPi",
	"VoltaFPGA",
	"SolderingIron",
	"SolderStation",
	"Multimeter",
	"Oscilloscope",
	"PowerSupply",
	"LabStool",
	"CircuitVerseLogo",
}

-- Breadboard components that use a kit mesh. Resistors stay procedural: their colour bands encode the
-- value, and the kit mesh has fixed bands.
local BY_SIM: { [string]: string } = {
	led = "LED",
	button = "TactileButton",
	logicic = "ChipDIP14",
	timer555 = "ChipDIP14",
	opamp2 = "ChipDIP14",
	comparator2 = "ChipDIP14",
}
local BY_ID: { [string]: string } = {
	capacitor_elec = "CapacitorElectrolytic",
}

function AssetKit.ComponentName(def: any): string?
	return BY_ID[def.id] or BY_SIM[def.sim]
end

function AssetKit.Folder(): Instance?
	local root = ReplicatedStorage:FindFirstChild(AssetKit.FolderName)
	return root and root:FindFirstChild("Kit")
end

function AssetKit.Template(name: string?): Instance?
	if not name then return nil end
	local kit = AssetKit.Folder()
	return kit and kit:FindFirstChild(name)
end

function AssetKit.Installed(): boolean
	return AssetKit.Folder() ~= nil
end

local function boundsOf(inst: Instance): (CFrame, Vector3)
	if inst:IsA("Model") then return inst:GetBoundingBox() end
	local p = inst :: BasePart
	return p.CFrame, p.Size
end

local function setPivot(inst: Instance, cf: CFrame)
	if inst:IsA("Model") then
		inst:PivotTo(cf)
	else
		(inst :: BasePart).CFrame = cf
	end
end

local function scaleBy(inst: Instance, k: number)
	if math.abs(k - 1) < 1e-4 then return end
	if inst:IsA("Model") then
		inst:ScaleTo(inst:GetScale() * k)
	else
		local p = inst :: BasePart
		p.Size *= k
	end
end

-- Clone `template` and fit it so its longest horizontal extent equals `length` along frame's X axis,
-- centred on frame's origin, with its lowest point at frame's surface (frame Y = up) plus `lift`.
function AssetKit.Fit(template: Instance, frame: CFrame, length: number, lift: number?): Instance
	local inst = template:Clone()
	-- normalise rotation so the bounding box is axis-aligned in the template's own frame
	local cf, size = boundsOf(inst)
	local yaw = size.Z > size.X and math.pi / 2 or 0
	local horizontal = math.max(size.X, size.Z)
	local k = horizontal > 1e-3 and length / horizontal or 1
	scaleBy(inst, k)
	cf, size = boundsOf(inst)
	-- offset from the bounding-box centre to the instance pivot, kept while re-posing
	local pivot = inst:IsA("Model") and (inst :: Model):GetPivot() or (inst :: BasePart).CFrame
	local rel = cf:ToObjectSpace(pivot)
	local target = frame * CFrame.Angles(0, yaw, 0) * CFrame.new(0, size.Y / 2 + (lift or 0), 0)
	setPivot(inst, target * rel)
	for _, d in ipairs(inst:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
		end
	end
	if inst:IsA("BasePart") then
		inst.Anchored = true
		inst.CanCollide = false
	end
	return inst
end

-- World-space bounding-box size of a fitted instance.
function AssetKit.Size(inst: Instance): Vector3
	local _, size = boundsOf(inst)
	return size
end

-- Tint the non-metal parts of an instance (LED glass follows the component colour; legs stay metal).
function AssetKit.Tint(inst: Instance, color: Color3)
	local parts = inst:IsA("BasePart") and { inst } or {}
	for _, d in ipairs(inst:GetDescendants()) do
		if d:IsA("BasePart") then table.insert(parts, d) end
	end
	for _, p in ipairs(parts) do
		local part = p :: BasePart
		if part.Material ~= Enum.Material.Metal then part.Color = color end
	end
end

return AssetKit
