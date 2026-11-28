-- CircuitVerse NPC animator: plays an idle loop on every NPC rig and a "talk" gesture when a player
-- interacts with them.
--   * Idle: the rig's stock R15 idle (Roblox-provided default animation shipped with the rig).
--   * Talk: rig attribute TalkAnimationId (a published animation asset). In Studio playtests the
--     generated clip ServerStorage.CircuitVerseAnimations.MentorExplain is registered locally instead,
--     so it can be previewed before publishing (see ASSET_CATALOG.md › Animations).
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local ServerStorage = game:GetService("ServerStorage")

local function studioClip(name: string): string?
	if not RunService:IsStudio() then return nil end
	local folder = ServerStorage:FindFirstChild("CircuitVerseAnimations")
	local clip = folder and folder:FindFirstChild(name)
	if not clip then return nil end
	local ok, id = pcall(KeyframeSequenceProvider.RegisterKeyframeSequence, KeyframeSequenceProvider, clip)
	return ok and id or nil
end

local function setup(rig: Model)
	local hum = rig:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	local animator = hum:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = hum
	end
	local root = rig:FindFirstChild("HumanoidRootPart")
	-- idle from the rig's own Animate set
	local idleAnim = rig:FindFirstChild("Animate") and rig.Animate:FindFirstChild("idle") and rig.Animate.idle:FindFirstChildOfClass("Animation")
	if idleAnim then
		local ok, track = pcall(animator.LoadAnimation, animator, idleAnim)
		if ok then
			track.Looped = true
			track.Priority = Enum.AnimationPriority.Idle
			track:Play()
		end
	end
	local talkId = rig:GetAttribute("TalkAnimationId") or (rig.Name == "Professor Iris Kade" and studioClip("MentorExplain")) or nil
	local talkTrack
	if talkId and talkId ~= "" then
		local a = Instance.new("Animation")
		a.AnimationId = talkId
		local ok, track = pcall(animator.LoadAnimation, animator, a)
		if ok then
			talkTrack = track
			track.Priority = Enum.AnimationPriority.Action
		end
	end
	local prompt = root and root:FindFirstChildOfClass("ProximityPrompt")
	if prompt and talkTrack then
		prompt.Triggered:Connect(function()
			if not talkTrack.IsPlaying then talkTrack:Play(0.2) end
		end)
	end
end

for _, tag in ipairs({ "CVMentor", "CVSpecialist" }) do
	for _, rig in ipairs(CollectionService:GetTagged(tag)) do task.spawn(setup, rig) end
	CollectionService:GetInstanceAddedSignal(tag):Connect(setup)
end
