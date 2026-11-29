-- CircuitVerse NPC builder (Edit mode): the lab mentor and lab specialists.
--   require(game.ServerStorage.CircuitVerseBuilders:Clone().NPCs).Build()
-- Rigs are standard R15 humanoids built from a HumanoidDescription (no external assets).
-- Animations are generated separately in Studio and stored under each rig (see ASSET_CATALOG.md).
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")

local NPCs = {}

local ROSTER = {
	{
		name = "Professor Iris Kade",
		title = "Lab Mentor",
		pos = Vector3.new(-20, 0, 104),
		face = Vector3.new(0, 0, 118),
		tag = "CVMentor",
		skin = Color3.fromRGB(198, 140, 105),
		shirt = Color3.fromRGB(240, 240, 245),
		pants = Color3.fromRGB(40, 44, 70),
	},
	{
		name = "Dev Okafor",
		title = "Embedded Specialist",
		pos = Vector3.new(-25, 0, -50),
		face = Vector3.new(0, 0, -69),
		tag = "CVSpecialist",
		skin = Color3.fromRGB(120, 80, 55),
		shirt = Color3.fromRGB(16, 120, 90),
		pants = Color3.fromRGB(30, 30, 36),
	},
	{
		name = "Mira Solis",
		title = "Soldering Technician",
		pos = Vector3.new(-50, 0, 75),
		face = Vector3.new(-72, 0, 55),
		tag = "CVSpecialist",
		skin = Color3.fromRGB(230, 190, 160),
		shirt = Color3.fromRGB(200, 100, 40),
		pants = Color3.fromRGB(50, 50, 60),
	},
	{
		name = "Theo Brandt",
		title = "FPGA Engineer",
		pos = Vector3.new(50, 0, 10),
		face = Vector3.new(72, 0, -7),
		tag = "CVSpecialist",
		skin = Color3.fromRGB(240, 200, 175),
		shirt = Color3.fromRGB(110, 60, 180),
		pants = Color3.fromRGB(30, 30, 40),
	},
}

function NPCs.Build()
	local folder = workspace:FindFirstChild("NPCs") or Instance.new("Folder")
	folder.Name = "NPCs"
	folder.Parent = workspace
	for _, c in ipairs(folder:GetChildren()) do
		c:Destroy()
	end
	local made = {}
	for _, n in ipairs(ROSTER) do
		local desc = Instance.new("HumanoidDescription")
		desc.HeadColor, desc.TorsoColor = n.skin, n.shirt
		desc.LeftArmColor, desc.RightArmColor = n.skin, n.skin
		desc.LeftLegColor, desc.RightLegColor = n.pants, n.pants
		local ok, rig = pcall(Players.CreateHumanoidModelFromDescription, Players, desc, Enum.HumanoidRigType.R15)
		if ok and rig then
			rig.Name = n.name
			local hum = rig:FindFirstChildOfClass("Humanoid")
			hum.DisplayName = n.name .. "\n" .. n.title
			hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
			hum.NameDisplayDistance = 40
			local root = rig:FindFirstChild("HumanoidRootPart")
			rig:PivotTo(CFrame.lookAt(n.pos + Vector3.new(0, 3.05, 0), n.face + Vector3.new(0, 3.05, 0)))
			for _, p in ipairs(rig:GetDescendants()) do
				if p:IsA("BasePart") then p.Anchored = p == root end
			end
			-- lab coat accent: a simple neon badge
			local torso = rig:FindFirstChild("UpperTorso")
			if torso then
				local badge = Instance.new("Part")
				badge.Name = "Badge"
				badge.Size = Vector3.new(0.35, 0.25, 0.05)
				badge.Color = Color3.fromRGB(139, 92, 246)
				badge.Material = Enum.Material.Neon
				badge.CanCollide = false
				badge.Massless = true
				badge.CFrame = torso.CFrame * CFrame.new(0.35, 0.3, -torso.Size.Z / 2 - 0.03)
				local weld = Instance.new("WeldConstraint")
				weld.Part0, weld.Part1 = torso, badge
				weld.Parent = badge
				badge.Parent = rig
			end
			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = "Talk"
			prompt.ObjectText = n.title
			prompt.MaxActivationDistance = 10
			prompt.RequiresLineOfSight = false
			prompt.Parent = root
			rig:SetAttribute("Title", n.title)
			CollectionService:AddTag(rig, n.tag)
			rig.Parent = folder
			table.insert(made, rig.Name)
		else
			warn("NPC build failed for " .. n.name .. ": " .. tostring(rig))
		end
	end
	return made
end

return NPCs
