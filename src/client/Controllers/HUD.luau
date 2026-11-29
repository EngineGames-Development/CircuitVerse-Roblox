-- CircuitVerse HUD: loading screen, top bar (rank, XP, coins, tier), navigation dock, toasts.
local TweenService = game:GetService("TweenService")
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Config = require(OW.Shared.Config)
local Kit = require(script.Parent.Parent.UI.Kit)
local State = require(script.Parent.State)
local T = Kit.Theme
local New = Kit.New

local HUD = {}
HUD.OpenMenu = nil -- set by Menus

local function loadingScreen(gui)
	local shade = New(
		"Frame",
		{ Name = "Loading", Size = UDim2.fromScale(1, 1), BackgroundColor3 = T.Bg, ZIndex = 50, Parent = gui },
		{ Kit.Gradient(Color3.fromRGB(20, 16, 40), T.Bg, 135) }
	)
	local logo = Kit.Label({
		Text = "Circuit<font color='#22D3EE'>Verse</font>",
		Rich = true,
		Font = T.FontBold,
		TextSize = 64,
		AlignX = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 80),
		Position = UDim2.fromScale(0, 0.38),
		Parent = shade,
		ZIndex = 51,
	})
	Kit.Label({
		Text = "ELECTRONICS LAB",
		Font = T.Font,
		TextSize = 18,
		Color = T.Subtext,
		AlignX = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 24),
		Position = UDim2.fromScale(0, 0.38):Lerp(UDim2.new(0, 0, 0.38, 84), 1),
		Parent = shade,
		ZIndex = 51,
	})
	local set, bar = Kit.Bar(shade, UDim2.fromOffset(320, 6), T.Accent, UDim2.new(0.5, -160, 0.6, 0))
	bar.ZIndex = 51
	local tips = {
		"Tip: holes a–e in one column are connected inside the breadboard.",
		"Tip: LEDs need a resistor: R = (Vs − Vf) / I.",
		"Tip: sandbox benches have every component for free.",
		"Tip: the oscilloscope can probe any hole: click CH1, then a hole.",
	}
	local tip = Kit.Label({
		Text = tips[math.random(1, #tips)],
		Color = T.Subtext,
		AlignX = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.new(0, 0, 0.6, 18),
		Parent = shade,
		ZIndex = 51,
	})
	tip.TextSize = 14
	set(0.3)
	return shade, set, logo
end

function HUD.Init(gui: ScreenGui)
	local shade, setLoad = loadingScreen(gui)
	-- top bar
	local top = Kit.Panel({
		Name = "TopBar",
		Size = UDim2.fromOffset(590, 58),
		Position = UDim2.new(0.5, 0, 0, 10),
		AnchorPoint = Vector2.new(0.5, 0),
		Parent = gui,
		Transparency = 0.12,
	})
	Kit.Label({
		Text = "Circuit<font color='#22D3EE'>Verse</font>",
		Rich = true,
		Font = T.FontBold,
		TextSize = 20,
		Size = UDim2.fromOffset(150, 58),
		Position = UDim2.fromOffset(16, 0),
		Parent = top,
	})
	local rank = Kit.Label({
		Name = "Rank",
		Text = "Hobbyist",
		Font = T.FontBold,
		TextSize = 14,
		Size = UDim2.fromOffset(200, 20),
		Position = UDim2.fromOffset(182, 9),
		Parent = top,
	})
	local setXp = Kit.Bar(top, UDim2.fromOffset(200, 6), T.Accent, UDim2.fromOffset(182, 33))
	local xpText =
		Kit.Label({ Text = "0 XP", Color = T.Subtext, TextSize = 11, Size = UDim2.fromOffset(200, 14), Position = UDim2.fromOffset(182, 40), Parent = top })
	local tier = Kit.Chip(top, "TIER 0", T.Accent)
	tier.Position = UDim2.fromOffset(398, 18)
	local coins = Kit.Label({
		Name = "Coins",
		Text = "◆ 0",
		Font = T.FontBold,
		TextSize = 18,
		Color = Color3.fromRGB(253, 224, 71),
		Size = UDim2.fromOffset(110, 58),
		Position = UDim2.new(1, -120, 0, 0),
		AlignX = Enum.TextXAlignment.Right,
		Parent = top,
	})
	local saveWarn = Kit.Label({
		Text = "⚠ not saving",
		Color = T.Warn,
		TextSize = 11,
		Size = UDim2.fromOffset(110, 14),
		Position = UDim2.new(1, -120, 1, -16),
		AlignX = Enum.TextXAlignment.Right,
		Parent = top,
	})
	saveWarn.Visible = false
	-- navigation dock
	local dock = Kit.Panel({
		Name = "Dock",
		Size = UDim2.fromOffset(64, 430),
		Position = UDim2.new(0, 12, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		Parent = gui,
		Transparency = 0.12,
	})
	local list = Kit.List(Enum.FillDirection.Vertical, 6, Enum.HorizontalAlignment.Center)
	list.Parent = dock
	Kit.Pad(8).Parent = dock
	local items = {
		{ "missions", "◎", "Missions" },
		{ "career", "★", "Career" },
		{ "inventory", "▤", "Parts" },
		{ "shop", "◆", "Shop" },
		{ "projects", "⬒", "Projects" },
		{ "multiplayer", "⚇", "Social" },
		{ "learn", "?", "Learn" },
		{ "settings", "⚙", "Settings" },
	}
	for i, it in ipairs(items) do
		local b = Kit.Button({ Name = it[1], Text = it[2], Size = UDim2.fromOffset(46, 42), Style = "ghost", TextSize = 20, Order = i, Parent = dock })
		local tip =
			Kit.Label({ Text = it[3], TextSize = 12, Size = UDim2.fromOffset(80, 18), Position = UDim2.new(1, 8, 0.5, -9), Parent = b, Color = T.Subtext })
		tip.Visible = false
		b.MouseEnter:Connect(function()
			tip.Visible = true
		end)
		b.MouseLeave:Connect(function()
			tip.Visible = false
		end)
		b.Activated:Connect(function()
			Kit.Click()
			if HUD.OpenMenu then HUD.OpenMenu(it[1]) end
		end)
	end
	-- toast stack
	local toasts = New(
		"Frame",
		{ Name = "Toasts", Size = UDim2.new(0, 340, 1, -100), Position = UDim2.new(1, -350, 0, 80), BackgroundTransparency = 1, Parent = gui },
		{ Kit.List(Enum.FillDirection.Vertical, 8, Enum.HorizontalAlignment.Right) }
	)
	local colors =
		{ achievement = Color3.fromRGB(253, 224, 71), rank = T.Accent, tier = T.Accent2, warn = T.Warn, error = T.Bad, good = T.Good, purchase = T.Good }
	State.Notify:Connect(function(n)
		local c = colors[n.kind] or T.Accent2
		local card = Kit.Panel({
			Size = UDim2.new(1, 0, 0, n.text and 66 or 42),
			AnchorPoint = Vector2.new(0, 0),
			Position = UDim2.new(),
			Parent = toasts,
			Transparency = 0.05,
		})
		New(
			"Frame",
			{ Size = UDim2.new(0, 4, 1, -12), Position = UDim2.fromOffset(6, 6), BackgroundColor3 = c, BorderSizePixel = 0, Parent = card },
			{ Kit.Corner(2) }
		)
		Kit.Label({
			Text = n.title,
			Font = T.FontBold,
			TextSize = 15,
			Size = UDim2.new(1, -24, 0, 22),
			Position = UDim2.fromOffset(18, 8),
			Parent = card,
			Truncate = true,
		})
		if n.text then
			Kit.Label({
				Text = n.text,
				TextSize = 13,
				Color = T.Subtext,
				Wrap = true,
				Size = UDim2.new(1, -24, 0, 30),
				Position = UDim2.fromOffset(18, 30),
				Parent = card,
			})
		end
		task.delay(n.kind == "error" and 6 or 4.5, function()
			TweenService:Create(card, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()
			task.wait(0.3)
			card:Destroy()
		end)
	end)
	State.Changed:Connect(function(p)
		rank.Text = p.rank .. "  ·  " .. (p.tier and Config.Tiers[p.tier + 1].name or "")
		coins.Text = "◆ " .. tostring(math.floor(p.coins))
		tier.Text = "  TIER " .. p.tier .. "  "
		local cur = Config.Ranks[p.rankIndex].xp
		local nxt = p.nextRankXp
		if nxt then
			setXp((p.xp - cur) / (nxt - cur))
			xpText.Text = string.format("%d / %d XP", p.xp, nxt)
		else
			setXp(1)
			xpText.Text = p.xp .. " XP · max rank"
		end
		saveWarn.Visible = not p.persistent
		if shade.Parent then
			setLoad(1)
			task.delay(0.4, function()
				TweenService:Create(shade, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
				for _, d in ipairs(shade:GetDescendants()) do
					if d:IsA("TextLabel") then TweenService:Create(d, TweenInfo.new(0.4), { TextTransparency = 1 }):Play() end
					if d:IsA("Frame") then TweenService:Create(d, TweenInfo.new(0.4), { BackgroundTransparency = 1 }):Play() end
				end
				task.wait(0.6)
				shade:Destroy()
			end)
		end
	end)
	task.delay(12, function()
		if shade.Parent then shade:Destroy() end
	end)
	HUD.Top, HUD.Dock = top, dock
	-- small screens (phones): shrink the top bar and the dock to fit, and keep the dock clear of the
	-- top-left Roblox buttons; toasts get narrower
	local topScale, dockScale = Instance.new("UIScale"), Instance.new("UIScale")
	topScale.Parent, dockScale.Parent = top, dock
	local toasts = gui:FindFirstChild("Toasts")
	local function fit()
		local v = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
		topScale.Scale = math.clamp((v.X - 240) / 590, 0.55, 1)
		dockScale.Scale = math.clamp((v.Y - 130) / 430, 0.5, 1)
		dock.Position = UDim2.new(0, 12, 0.5, v.Y < 600 and 20 or 0)
		if toasts then
			local w = math.min(340, v.X * 0.42)
			toasts.Size = UDim2.new(0, w, 1, -100)
			toasts.Position = UDim2.new(1, -w - 10, 0, 80)
		end
	end
	fit()
	local function watch()
		if workspace.CurrentCamera then workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit) end
		fit()
	end
	watch()
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watch)
end

function HUD.SetVisible(on: boolean)
	if HUD.Top then HUD.Top.Visible = on end
	if HUD.Dock then HUD.Dock.Visible = on end
end

return HUD
