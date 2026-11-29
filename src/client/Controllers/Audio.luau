-- CircuitVerse Audio: sound categories, volume buses and the hooks the UI calls.
-- Sound asset ids live in AUDIO_IDS. All are free Creator Store audio from licensed sources only: the
-- official Roblox account, Pro Sound Effects and APM Music (libraries Roblox licensed for use in
-- experiences). Sources are listed in ASSET_CATALOG.md · Audio. An empty id is skipped silently.
local SoundService = game:GetService("SoundService")
local State = require(script.Parent.State)

local Audio = {}

local AUDIO_IDS = {
	-- UI (Roblox)
	click = "rbxassetid://15675032796", -- Roblox_UI_Small_Click
	hover = "", -- intentionally silent: hover fires constantly
	notify = "rbxassetid://15675085146", -- Roblox_UI_Indicator
	error = "rbxassetid://15675062723", -- Roblox_UI_Whistle_Low
	success = "rbxassetid://15675055424", -- Roblox_UI_Cute_Pop
	mission = "rbxassetid://15675043410", -- Roblox_UI_Tonal_Stinger
	-- interactions
	place = "rbxassetid://15675059323", -- Roblox_UI_Bright_Click
	wire = "rbxassetid://15675037413", -- Roblox_UI_Paper_Swipe
	remove = "rbxassetid://15675075163", -- Roblox_UI_Delete
	heat = "rbxassetid://9114542867", -- Fry Or Sizzle 1 (SFX), Pro Sound Effects
	feed = "rbxassetid://15675032796", -- Roblox_UI_Small_Click
	done = "rbxassetid://15675055424", -- Roblox_UI_Cute_Pop
	fail = "rbxassetid://9116279560", -- Lightning Flashes Quick Electrical Bursts 56 (SFX), Pro Sound Effects
	wick = "rbxassetid://15675046931", -- Roblox_UI_Sweep
	compile = "rbxassetid://15675024286", -- Roblox_UI_Whoosh_01
	run = "rbxassetid://15675028888", -- Roblox_UI_Whoosh_02
	-- loops
	ambience = "rbxassetid://9112825317", -- Machine Room 1 (SFX), Pro Sound Effects
	music = "rbxassetid://9042294497", -- Round About Now (No Percussion Version), APM Music
}

-- per-sound volume on top of the bus volume
local VOLUME = { heat = 0.35, fail = 0.5, ambience = 0.25, music = 0.6, feed = 0.4, click = 0.7 }

-- the sizzle plays while the iron is on a pad: a finished or failed joint stops it, and it never runs
-- longer than this as a safety net
local HEAT_MAX_SECONDS = 6
local heatToken = 0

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
		s.Volume = VOLUME[kind] or 1
		s.SoundGroup = groups[groupName]
		s.Parent = SoundService
		cache[kind] = s
	end
	return s
end

function Audio.Play(kind: string)
	local g = (kind == "click" or kind == "hover" or kind == "notify" or kind == "error" or kind == "success" or kind == "mission") and "UI" or "SFX"
	if kind == "done" or kind == "fail" then Audio.Stop("heat") end
	local s = get(kind, g)
	if not s then return end
	s:Play()
	if kind == "heat" then
		heatToken += 1
		local mine = heatToken
		task.delay(HEAT_MAX_SECONDS, function()
			if heatToken == mine then s:Stop() end
		end)
	end
end

function Audio.Stop(kind: string)
	local s = cache[kind]
	if s and s.IsPlaying then s:Stop() end
end

function Audio.Init()
	group("UI", 0.6)
	group("SFX", 0.8)
	group("Ambience", 0.5)
	group("Music", 0.3)
	local amb = get("ambience", "Ambience")
	if amb then
		amb.Looped = true
		amb:Play()
	end
	local music = get("music", "Music")
	if music then
		music.Looped = true
		music:Play()
	end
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
