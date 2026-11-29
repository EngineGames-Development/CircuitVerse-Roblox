-- CircuitVerse Interact: connects world objects to the UI. ProximityPrompts on benches and terminals,
-- tier doors that open locally once the player's tier allows it (the server still validates
-- every action inside), and the mentor NPC's dialogue.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Config = require(OW.Shared.Config)
local State = require(script.Parent.State)
local BenchClient = require(script.Parent.BenchClient)
local HUD = require(script.Parent.HUD)
local Menus = require(script.Parent.Parent.UI.Menus)
local Workstation = require(script.Parent.Parent.UI.Workstation)
local Kit = require(script.Parent.Parent.UI.Kit)

local Interact = {}
local screen
local openWindow

local opening = false
local function openBench(model: Instance)
	local id = model:GetAttribute("BenchId")
	if not id or opening then return end
	-- one open at a time: a second trigger while the server request is in flight would race the first
	opening = true
	local ok, err = pcall(function()
		if openWindow then openWindow.close() end
		local s = BenchClient.Open(id)
		if not s then return end
		HUD.SetVisible(false)
		s.sound = Interact.Sound
		openWindow = Workstation.Open(screen, s, function()
			openWindow = nil
			BenchClient.Close()
			HUD.SetVisible(true)
		end)
	end)
	opening = false
	if not ok then warn("[CV/Interact] opening bench failed: " .. tostring(err)) end
end
Interact.OpenBench = openBench

-- Owner plates follow the server attribute. With streaming the plate can arrive after the bench model, so the
-- label is looked up on every update, and each model is hooked once even if it streams in again.
local hookedBenches = setmetatable({}, { __mode = "k" })
local function setupBench(model: Instance)
	if hookedBenches[model] then return end
	hookedBenches[model] = true
	local function upd()
		local plate = model:FindFirstChild("OwnerPlate", true)
		local label = plate and plate:FindFirstChildWhichIsA("TextLabel", true)
		if label then
			local owner = model:GetAttribute("Owner")
			label.Text = (owner and owner ~= "") and ("In use · " .. owner) or "Free"
		end
	end
	model:GetAttributeChangedSignal("Owner"):Connect(upd)
	model.DescendantAdded:Connect(function(d)
		if d.Name == "OwnerPlate" then task.defer(upd) end
	end)
	upd()
end

local function setupDoor(door: BasePart)
	local function apply()
		local p = State.Profile
		local need = door:GetAttribute("RequiredTier") or 0
		local open = p and p.tier >= need
		-- labs are open to everyone; the glass only shows whether the lab's rewards are unlocked yet
		door.CanCollide = false
		TweenService:Create(door, TweenInfo.new(0.4), { Transparency = open and 0.92 or 0.7 }):Play()
	end
	State.Changed:Connect(apply)
	apply()
	door.Touched:Connect(function(hit)
		local p = State.Profile
		local need = door:GetAttribute("RequiredTier") or 0
		local early = p and p.tier < need
		if early and hit.Parent == Players.LocalPlayer.Character and not door:GetAttribute("_toastCd") then
			door:SetAttribute("_toastCd", true)
			local tier = Config.Tiers[need + 1]
			State.Toast(
				"info",
				"You're early: " .. (door:GetAttribute("LabTitle") or "Lab"),
				"Try anything here. The taster bench at the front has quick puzzles; missions pay out once you reach the rank of "
					.. Config.Ranks[tier.rank].name
					.. " (Tier "
					.. need
					.. ")."
			)
			task.delay(20, function()
				door:SetAttribute("_toastCd", nil)
			end)
		end
	end)
end

-- Mentor NPC dialogue: short, optional explanations of each lab.
local MENTOR_LINES = {
	"Welcome to CircuitVerse! I'm Professor Iris Kade. Everything here is simulated for real: wire it wrong and the LED really won't light.",
	"Start in the Main Workshop: the first missions teach Ohm's law with a breadboard, a resistor and an LED.",
	"Every lab is open to explore. Your rank grows with every mission and contract and unlocks each lab's rewards and parts: soldering, analog, embedded, computers, digital logic, FPGA, PCB and research.",
	"Stuck? Hover a hole on the breadboard to see everything connected to it, and read the Diagnostics panel: it tells you what's burning.",
	"Prefer to experiment? Purple sandbox benches give you every component free, at any rank.",
}
local SPECIALIST_LINES = {
	["Embedded Specialist"] = {
		"I'm Dev. This lab is all about making hardware obey code. setup() runs once, loop() runs forever.",
		"Never drive a motor straight from a GPIO pin: 40 mA is the limit. Use a MOSFET and a flyback diode.",
		"Serial.println is your best debugger. Print values, then compare them with the multimeter.",
	},
	["Soldering Technician"] = {
		"Mira here. Heat the pad AND the lead, then feed the solder into the joint, not onto the iron.",
		"A good joint is shiny and shaped like a little volcano. Dull and grainy means cold: wick it and redo it.",
		"Clean your tip on the sponge every few joints. An oxidised tip transfers heat badly.",
	},
	["FPGA Engineer"] = {
		"Theo, FPGA lab. In hardware everything happens at once: an always @(posedge clk) block is a bank of flip-flops.",
		"Use <= inside clocked blocks and = inside combinational ones. Mixing them is the classic bug.",
		"Simulate first! The Waveform tab shows exactly what your design does on every clock edge.",
	},
}
local function mentorDialog(npc)
	local i = 1
	local title = npc and npc:GetAttribute("Title") or "Lab Mentor"
	local lines = SPECIALIST_LINES[title] or MENTOR_LINES
	local w = Kit.Window(screen, (npc and npc.Name or "Professor Iris Kade") .. " · " .. title, UDim2.fromOffset(520, 240))
	local text = Kit.Label({ Text = lines[1], Wrap = true, Size = UDim2.new(1, 0, 0, 110), AlignY = Enum.TextYAlignment.Top, Parent = w.body, ZIndex = 13 })
	Kit.Button({
		Text = "Next ▶",
		Size = UDim2.fromOffset(110, 34),
		Position = UDim2.new(1, -110, 1, -40),
		Parent = w.body,
		ZIndex = 13,
		OnClick = function()
			i = i % #lines + 1
			text.Text = lines[i]
		end,
	})
	Kit.Button({
		Text = "Learning paths",
		Style = "cyan",
		Size = UDim2.fromOffset(140, 34),
		Position = UDim2.new(1, -260, 1, -40),
		Parent = w.body,
		ZIndex = 13,
		OnClick = function()
			w.close()
			Menus.Open("learn")
		end,
	})
end

function Interact.Init(gui: ScreenGui)
	screen = gui
	for _, m in ipairs(CollectionService:GetTagged("CVBench")) do
		task.spawn(setupBench, m)
	end
	CollectionService:GetInstanceAddedSignal("CVBench"):Connect(setupBench)
	for _, d in ipairs(CollectionService:GetTagged("CVTierDoor")) do
		setupDoor(d)
	end
	CollectionService:GetInstanceAddedSignal("CVTierDoor"):Connect(setupDoor)
	-- One listener for every prompt. Hooking each prompt when its tagged model appeared broke with streaming
	-- (the prompt can stream in later than the model, or the model again after streaming out); resolving the
	-- owner from the triggered prompt's ancestors at trigger time has neither problem.
	local terminals = { CVMissionBoard = "missions", CVShop = "shop", CVProjects = "projects", CVTools = "shop", CVCareer = "career", CVTutorial = "learn" }
	ProximityPromptService.PromptTriggered:Connect(function(prompt, plr)
		if plr ~= Players.LocalPlayer then return end
		local a = prompt.Parent
		while a and a ~= workspace do
			if CollectionService:HasTag(a, "CVBench") then
				task.spawn(openBench, a)
				return
			end
			for tag, menu in pairs(terminals) do
				if CollectionService:HasTag(a, tag) then
					Menus.Open(menu)
					return
				end
			end
			if CollectionService:HasTag(a, "CVMentor") or CollectionService:HasTag(a, "CVSpecialist") then
				mentorDialog(a)
				return
			end
			a = a.Parent
		end
	end)
	-- Studio-only test hook: lets automated UI tests open a bench or menu the same way the prompts do
	-- (the server still validates everything, so it grants nothing a player couldn't do). Never created
	-- in a live game.
	if game:GetService("RunService"):IsStudio() then
		local hook = Instance.new("BindableFunction")
		hook.Name = "CVTestHook"
		hook.OnInvoke = function(action, arg)
			if action == "openBench" then
				for _, m in ipairs(CollectionService:GetTagged("CVBench")) do
					if m:GetAttribute("BenchId") == arg then
						openBench(m)
						return openWindow ~= nil
					end
				end
				return false
			elseif action == "closeBench" then
				if openWindow then openWindow.close() end
				return true
			elseif action == "quickStart" then
				-- replay the new-player flow without touching the saved profile's progress
				local QuickStart = require(script.Parent.Parent.UI.QuickStart)
				QuickStart.Force = arg ~= false
				require(script.Parent.Onboarding).Refresh()
				return true
			elseif action == "openMenu" then
				Menus.Open(arg)
				return true
			elseif action == "platform" then
				-- emulate an input kind / screen class: { input = "touch" | "gamepad" | "vr" | "mouse", compact = bool }, nil resets
				local Platform = require(script.Parent.Platform)
				Platform.Override = arg
				Platform.Changed:Fire("override")
				return true
			end
			return nil
		end
		hook.Parent = gui
	end
	-- leaderboard wall
	task.spawn(function()
		while true do
			task.wait(5)
			local board = State.Leaderboard
			if board then
				for _, wall in ipairs(CollectionService:GetTagged("CVLeaderboard")) do
					local label = wall:FindFirstChildWhichIsA("TextLabel", true)
					local lines = { "TOP ENGINEERS" }
					for i, e in ipairs(board.xp or {}) do
						if i > 6 then break end
						table.insert(lines, i .. ". " .. e.name .. " · " .. e.rank)
					end
					if label then label.Text = table.concat(lines, "\n") end
				end
			end
		end
	end)
end

function Interact.Sound(kind: string)
	if Interact.PlaySound then Interact.PlaySound(kind) end
end

return Interact
