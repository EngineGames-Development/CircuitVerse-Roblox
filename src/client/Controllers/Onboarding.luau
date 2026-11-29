-- CircuitVerse Onboarding: points a brand-new player at their first bench and makes the first win show up
-- in the world. Client-only and cosmetic: the beacon, guide beam and lamp exist only on this client, and
-- nothing here grants progress (the mission is verified by the server as usual).
--
--   * While the first mission isn't done: the player's own plot bench (or a free Workshop bench) gets an
--     outline, a "Start here" label and a beam from the character to it.
--   * When the Quick Start LED lights: a lamp switches on above that bench with a burst of sparks, and the
--     beacon moves to the mission board.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local State = require(script.Parent.State)
local QuickStart = require(script.Parent.Parent.UI.QuickStart)

local Onboarding = {}

local player = Players.LocalPlayer
local current: { target: Instance?, kind: string, parts: { Instance } }? = nil

local function firstDone(p): boolean
	if QuickStart.Force then return false end
	return p ~= nil and ((p.tutorial and p.tutorial.done) or (p.missions and p.missions[QuickStart.MissionId] ~= nil))
end

local function findBench(id: string): Model?
	for _, m in ipairs(CollectionService:GetTagged("CVBench")) do
		if m:GetAttribute("BenchId") == id then return m :: Model end
	end
	return nil
end

-- the player's personal plot if they have one, else the first Workshop bench nobody owns
local function startBench(): Model?
	local slot = player:GetAttribute("CVPlot")
	if slot then
		local m = findBench("Plot" .. tostring(slot))
		if m then return m end
	end
	for i = 1, 6 do
		local m = findBench("Workshop_" .. i)
		if m and (m:GetAttribute("Owner") or "") == "" and not m:GetAttribute("Sandbox") then return m end
	end
	return findBench("Workshop_1")
end

local function anchorPart(target: Instance): BasePart?
	if target:IsA("BasePart") then return target end
	local top = target:FindFirstChild("Top")
	if top and top:IsA("BasePart") then return top end
	return target:FindFirstChildWhichIsA("BasePart", true)
end

local function clear()
	if current then
		for _, p in ipairs(current.parts) do
			p:Destroy()
		end
	end
	current = nil
end

local function beacon(target: Instance, label: string, sub: string, kind: string)
	clear()
	local part = anchorPart(target)
	if not part then return end
	local parts = {}
	local hl = Instance.new("Highlight")
	hl.Name = "CVStartHere"
	hl.FillTransparency = 0.85
	hl.FillColor = Color3.fromRGB(34, 211, 238)
	hl.OutlineColor = Color3.fromRGB(34, 211, 238)
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Adornee = target
	hl.Parent = target
	table.insert(parts, hl)
	local bb = Instance.new("BillboardGui")
	bb.Name = "CVStartHereLabel"
	bb.Size = UDim2.fromOffset(220, 64)
	bb.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
	bb.AlwaysOnTop = true
	bb.Adornee = part
	bb.Parent = part
	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, 0, 0, 34)
	title.BackgroundTransparency = 1
	title.Text = label
	title.Font = Enum.Font.GothamBlack
	title.TextSize = 26
	title.TextColor3 = Color3.fromRGB(34, 211, 238)
	title.TextStrokeTransparency = 0.4
	title.Parent = bb
	local subLabel = title:Clone()
	subLabel.Position = UDim2.fromOffset(0, 34)
	subLabel.Size = UDim2.new(1, 0, 0, 24)
	subLabel.Text = sub
	subLabel.Font = Enum.Font.GothamBold
	subLabel.TextSize = 16
	subLabel.TextColor3 = Color3.new(1, 1, 1)
	subLabel.Parent = bb
	TweenService:Create(bb, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { StudsOffsetWorldSpace = Vector3.new(0, 5.8, 0) })
		:Play()
	table.insert(parts, bb)
	-- guide beam from the character to the target
	local a1 = Instance.new("Attachment")
	a1.Name = "CVGuideEnd"
	a1.Position = Vector3.new(0, part.Size.Y / 2 + 0.5, 0)
	a1.Parent = part
	table.insert(parts, a1)
	local beam = Instance.new("Beam")
	beam.Name = "CVGuideBeam"
	beam.Attachment1 = a1
	beam.Width0, beam.Width1 = 0.35, 0.35
	beam.Color = ColorSequence.new(Color3.fromRGB(34, 211, 238))
	beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 0.6) })
	beam.LightEmission = 1
	beam.FaceCamera = true
	beam.TextureSpeed = 1.5
	beam.Segments = 20
	beam.Parent = part
	table.insert(parts, beam)
	local function hookChar(char)
		local root = char and char:WaitForChild("HumanoidRootPart", 10)
		if not root or not beam.Parent then return end
		local a0 = root:FindFirstChild("CVGuideStart") or Instance.new("Attachment")
		a0.Name = "CVGuideStart"
		a0.Parent = root
		beam.Attachment0 = a0
	end
	task.spawn(hookChar, player.Character)
	local conn = player.CharacterAdded:Connect(hookChar)
	table.insert(
		parts,
		{
			Destroy = function()
				conn:Disconnect()
			end,
		} :: any
	)
	current = { target = target, kind = kind, parts = parts }
end

-- the world reacts to the first circuit: a lamp lights up over the bench
local function lampOver(benchModel: Instance)
	local part = anchorPart(benchModel)
	if not part then return end
	local bulb = Instance.new("Part")
	bulb.Name = "CVFirstLightLamp"
	bulb.Shape = Enum.PartType.Ball
	bulb.Size = Vector3.new(1.4, 1.4, 1.4)
	bulb.Anchored, bulb.CanCollide, bulb.CanQuery = true, false, false
	bulb.Material = Enum.Material.Neon
	bulb.Color = Color3.fromRGB(60, 60, 66)
	bulb.CFrame = part.CFrame * CFrame.new(0, 6, 0)
	bulb.Parent = workspace
	local light = Instance.new("PointLight")
	light.Range = 18
	light.Brightness = 0
	light.Color = Color3.fromRGB(255, 214, 120)
	light.Parent = bulb
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 220, 120))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.35, 0)
	sparks.Speed = NumberRange.new(6, 12)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Lifetime = NumberRange.new(0.6, 1.1)
	sparks.Rate = 0
	sparks.Parent = bulb
	TweenService:Create(bulb, TweenInfo.new(0.6), { Color = Color3.fromRGB(255, 214, 120) }):Play()
	TweenService:Create(light, TweenInfo.new(0.6), { Brightness = 2.5 }):Play()
	sparks:Emit(60)
	return bulb
end

function Onboarding.Refresh()
	local p = State.Profile
	if not p then return end
	if not firstDone(p) then
		if not (current and current.kind == "bench") then
			local bench = startBench()
			if bench then beacon(bench, "⚡ START HERE", "Walk up and press E", "bench") end
		end
	elseif current and current.kind == "bench" then
		clear()
	end
end

function Onboarding.Init(openMissions: () -> ())
	QuickStart.OpenMissions = function()
		clear()
		openMissions()
	end
	QuickStart.OnWin = function(s)
		if s.model then lampOver(s.model) end
		local board = CollectionService:GetTagged("CVMissionBoard")[1]
		if board then beacon(board, "NEXT MISSION", "Pick one on the board", "board") end
	end
	State.Changed:Connect(function()
		Onboarding.Refresh()
	end)
	player:GetAttributeChangedSignal("CVPlot"):Connect(function()
		if current and current.kind == "bench" then clear() end
		Onboarding.Refresh()
	end)
	-- benches stream in and out: retry until the start bench exists
	CollectionService:GetInstanceAddedSignal("CVBench"):Connect(function()
		if not current then Onboarding.Refresh() end
	end)
	Onboarding.Refresh()
end

-- leaving the board beacon up after the player has opened the mission menu would be noise
function Onboarding.ClearBoardBeacon()
	if current and current.kind == "board" then clear() end
end

return Onboarding
