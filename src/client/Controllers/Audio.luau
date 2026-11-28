-- CircuitVerse Audio: sound categories, volume buses and the hooks the UI calls.
-- Sound asset ids live in AUDIO_IDS. Every id is empty until real, licensed/original audio has
-- been uploaded (see ASSET_CATALOG.md · Audio). Empty ids are skipped silently, so the game is
-- fully playable without audio; nothing here claims audio exists when it does not.
local SoundService = game:GetService("SoundService")
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local State = require(script.Parent.State)

local Audio = {}

local AUDIO_IDS = {
	-- UI
	click = "", hover = "", notify = "", error = "", success = "", mission = "",
	-- interactions
	place = "", wire = "", remove = "", heat = "", feed = "", done = "", fail = "", wick = "",
	compile = "", run = "",
	-- loops
	ambience = "", music = "",
}

local groups = {}
local function group(name: string, volume: number)
	local g = SoundService:FindFirstChild("CV" .. name) or Instance.new("SoundGroup")
	g.Name = "CV" .. name
	g.Volume = volume
	g.Parent = SoundService
	groups[name] = g
	return g
end

local cache = {}
local function get(kind: string, groupName: string)
	local id = AUDIO_IDS[kind]
	if not id or id == "" then return nil end
	local s = cache[kind]
	if not s then
		s = Instance.new("Sound")
		s.Name = kind
		s.SoundId = id
		s.SoundGroup = groups[groupName]
		s.Parent = SoundService
		cache[kind] = s
	end
	return s
end

function Audio.Play(kind: string)
	local g = (kind == "click" or kind == "hover" or kind == "notify" or kind == "error" or kind == "success" or kind == "mission") and "UI" or "SFX"
	local s = get(kind, g)
	if s then s:Play() end
end

function Audio.Init()
	group("UI", 0.6)
	group("SFX", 0.8)
	group("Ambience", 0.5)
	group("Music", 0.3)
	local amb = get("ambience", "Ambience")
	if amb then amb.Looped = true amb:Play() end
	local music = get("music", "Music")
	if music then music.Looped = true music:Play() end
	State.Changed:Connect(function(p)
		if p and p.settings then
			groups.SFX.Volume = p.settings.sfx
			groups.UI.Volume = p.settings.sfx * 0.8
			groups.Ambience.Volume = p.settings.env
			groups.Music.Volume = p.settings.music
		end
	end)
	State.Notify:Connect(function(n)
		Audio.Play(n.kind == "error" and "error" or ((n.kind == "achievement" or n.kind == "rank") and "mission" or "notify"))
	end)
end

Audio.Ids = AUDIO_IDS
return Audio
