-- CircuitVerse QuickStart: the first-minutes coach. On a new player's first breadboard it shows one tiny
-- step at a time, picks the right tool or part for them, and makes the next click targets pulse (with a
-- larger click area than the 9 px holes). The current step is derived from the circuit itself, so doing
-- things in another order, or undoing them, just moves the coach. When the LED lights it celebrates, the
-- server verifies and rewards the mission as usual, and the world reacts (QuickStart.OnWin).
--
-- Nothing here is trusted: the coach only drives the same editor actions a player could click, and the
-- mission is still checked by MissionService.
local TweenService = game:GetService("TweenService")
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Net = require(OW.Net.Net)
local Registry = require(OW.Shared.ComponentRegistry)
local Kit = require(script.Parent.Kit)
local State = require(script.Parent.Parent.Controllers.State)
local T = Kit.Theme
local New = Kit.New

local QuickStart = {}
QuickStart.MissionId = "t0_first_light"
QuickStart.OnWin = nil :: ((s: any) -> ())?
-- Studio test hook only (Interact.CVTestHook "quickStart"): treat this player as new
QuickStart.Force = false

-- The same circuit as the mission's reference solution (tests/Missions.spec): PSU → + rail → resistor →
-- LED → − rail → PSU.
local STEPS = {
	{ title = "Power in", text = "Click the glowing PSU + terminal, then the glowing hole.", tool = "wire", wire = { "PSU:+", "1,1" } },
	{ title = "Power out", text = "Now PSU − to the blue rail.", tool = "wire", wire = { "PSU:-", "1,0" } },
	{ title = "Resistor", text = "Click the glowing hole to drop a resistor. It keeps the LED from burning out.", place = { "resistor", 5, 3 } },
	{ title = "LED", text = "Drop the LED next to it.", place = { "led_red", 8, 4 } },
	{ title = "Feed it", text = "Wire the red + rail to the resistor.", tool = "wire", wire = { "2,1", "5,2" } },
	{ title = "Close the loop", text = "Wire the LED back to the blue − rail.", tool = "wire", wire = { "9,2", "3,0" } },
	{ title = "Switch on", text = "Press OUTPUT ON.", power = true },
}

function QuickStart.ShouldRun(s): boolean
	local p = State.Profile
	if not p or s.kind ~= "breadboard" or s.role == "viewer" or s.state.puzzleBench then return false end
	if QuickStart.Force then return true end
	if p.tutorial and p.tutorial.done then return false end
	if p.missions and p.missions[QuickStart.MissionId] then return false end
	return true
end

local function hasWire(circuit, a: string, b: string): boolean
	for _, w in pairs(circuit.wires) do
		if (w.a == a and w.b == b) or (w.a == b and w.b == a) then return true end
	end
	return false
end

local function hasComp(circuit, typeId: string, x: number, y: number): boolean
	for _, c in pairs(circuit.comps) do
		if c.type == typeId and c.x == x and c.y == y then return true end
	end
	return false
end

local function stepDone(step, s): boolean
	local circuit = s.circuit
	if step.wire then return hasWire(circuit, step.wire[1], step.wire[2]) end
	if step.place then return hasComp(circuit, step.place[1], step.place[2], step.place[3]) end
	if step.power then return circuit.bench and circuit.bench.psuOn == true end
	return false
end

local function ledLit(s): boolean
	local solver = s.runner and s.runner.solver
	if not solver then return false end
	for id, c in pairs(s.circuit.comps) do
		local def = Registry.Get(c.type)
		if def and def.sim == "led" then
			local st = solver:State(id)
			if st and st.on then return true end
		end
	end
	return false
end

-- a pulsing ring plus a bigger invisible click pad over a target button
local function marker(target: GuiObject, onClick: () -> (), onHover: ((boolean) -> ())?)
	local pad = 26
	local ring = New("Frame", {
		Name = "QuickStartRing",
		Size = UDim2.new(1, pad, 1, pad),
		Position = UDim2.fromOffset(-pad / 2, -pad / 2),
		BackgroundColor3 = T.Accent2,
		BackgroundTransparency = 0.75,
		ZIndex = 30,
		Parent = target,
	}, { Kit.Corner(999), Kit.Stroke(T.Accent2, 3) })
	local stroke = ring:FindFirstChildOfClass("UIStroke")
	local tween =
		TweenService:Create(stroke :: UIStroke, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.8 })
	tween:Play()
	local hit = New("TextButton", {
		Name = "QuickStartPad",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = 31,
		Parent = ring,
	})
	hit.Activated:Connect(onClick)
	if onHover then
		hit.MouseEnter:Connect(function()
			onHover(true)
		end)
		hit.MouseLeave:Connect(function()
			onHover(false)
		end)
	end
	return ring
end

local function confetti(screen: ScreenGui)
	local colors = { T.Accent, T.Accent2, T.Good, Color3.fromRGB(253, 224, 71), Color3.fromRGB(244, 114, 182) }
	local layer = New("Frame", { Name = "Confetti", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 60, Parent = screen })
	for i = 1, 48 do
		local x = math.random()
		local bit = New("Frame", {
			Size = UDim2.fromOffset(math.random(6, 12), math.random(10, 18)),
			Position = UDim2.fromScale(x, -0.05),
			Rotation = math.random(0, 360),
			BackgroundColor3 = colors[(i % #colors) + 1],
			BorderSizePixel = 0,
			ZIndex = 60,
			Parent = layer,
		})
		TweenService:Create(bit, TweenInfo.new(1.4 + math.random() * 1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = UDim2.fromScale(x + (math.random() - 0.5) * 0.3, 1.05),
			Rotation = bit.Rotation + math.random(-360, 360),
		}):Play()
	end
	task.delay(3, function()
		layer:Destroy()
	end)
end

-- Attach to a breadboard editor. Returns a handle with :Destroy().
function QuickStart.Attach(editor, s, screen: ScreenGui, closeWindow: (() -> ())?)
	local self = { conns = {}, markers = {}, current = 0, won = false }
	local card = Kit.Panel({
		Name = "QuickStartCard",
		Size = UDim2.fromOffset(420, 92),
		Position = UDim2.new(0.5, 0, 0, 52),
		AnchorPoint = Vector2.new(0.5, 0),
		Parent = editor.root,
		Color = T.Panel2,
	})
	card.ZIndex = 40
	Kit.Stroke(T.Accent2, 2).Parent = card
	local stepLabel = Kit.Label({
		Text = "",
		Font = T.FontBold,
		TextSize = 12,
		Color = T.Accent2,
		Size = UDim2.new(1, -110, 0, 20),
		Position = UDim2.fromOffset(14, 8),
		Parent = card,
		ZIndex = 41,
	})
	local text = Kit.Label({
		Text = "",
		TextSize = 15,
		Wrap = true,
		Size = UDim2.new(1, -28, 0, 44),
		Position = UDim2.fromOffset(14, 30),
		AlignY = Enum.TextYAlignment.Top,
		Parent = card,
		ZIndex = 41,
	})
	local bar = New(
		"Frame",
		{ Size = UDim2.new(1, -28, 0, 4), Position = UDim2.new(0, 14, 1, -12), BackgroundColor3 = T.Bg, Parent = card, ZIndex = 41 },
		{ Kit.Corner(2) }
	)
	local fill = New("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = T.Accent2, Parent = bar, ZIndex = 42 }, { Kit.Corner(2) })
	Kit.Button({
		Name = "QuickStartSkip",
		Text = "Skip",
		Size = UDim2.fromOffset(56, 24),
		Position = UDim2.new(1, -66, 0, 6),
		Style = "ghost",
		Parent = card,
		TextSize = 12,
		ZIndex = 41,
		OnClick = function()
			Net.Request("Tutorial.Step", 99)
			self:Destroy()
		end,
	})

	local function clearMarkers()
		for _, m in ipairs(self.markers) do
			m:Destroy()
		end
		self.markers = {}
	end

	local function targetButton(key: string): GuiObject?
		return editor.holes[key] or editor.pointButtons[key]
	end

	local function show(i: number)
		clearMarkers()
		local step = STEPS[i]
		stepLabel.Text = string.format("QUICK START · STEP %d OF %d · %s", i, #STEPS, string.upper(step.title))
		text.Text = step.text
		TweenService:Create(fill, TweenInfo.new(0.25), { Size = UDim2.fromScale((i - 1) / #STEPS, 1) }):Play()
		if step.wire then
			if editor.tool ~= "wire" then editor:SetTool("wire") end
			for _, key in ipairs(step.wire) do
				local b = targetButton(key)
				if b then
					table.insert(
						self.markers,
						marker(b, function()
							editor:ClickPoint(key)
						end, function(on)
							editor:Hover(on and key or nil)
						end)
					)
				end
			end
		elseif step.place then
			local typeId, x, y = step.place[1], step.place[2], step.place[3]
			if editor.tool ~= "place" or editor.placeType ~= typeId then
				editor.placeType = typeId
				editor.rot = 0
				editor:SetTool("place")
			end
			local key = x .. "," .. y
			local b = targetButton(key)
			if b then
				table.insert(
					self.markers,
					marker(b, function()
						editor:ClickPoint(key)
					end, function(on)
						editor:Hover(on and key or nil)
					end)
				)
			end
		elseif step.power and editor.psuToggle then
			if editor.tool ~= "select" then editor:SetTool("select") end
			table.insert(
				self.markers,
				marker(editor.psuToggle, function()
					s.op({ k = "bench", settings = { psuOn = true } })
				end)
			)
		end
	end

	local function win()
		if self.won then return end
		self.won = true
		clearMarkers()
		TweenService:Create(fill, TweenInfo.new(0.25), { Size = UDim2.fromScale(1, 1) }):Play()
		stepLabel.Text = "QUICK START · DONE"
		text.Text = "⚡ It's alive! Power → resistor → LED: that's a real circuit. Checking it on the review server…"
		Kit.Sound("mission")
		confetti(screen)
		if QuickStart.OnWin then task.spawn(QuickStart.OnWin, s) end
		task.spawn(function()
			if s.flush then s.flush() end
			local ok, res = Net.Request("Mission.Submit", { mission = QuickStart.MissionId, bench = s.id })
			Net.Request("Tutorial.Step", 99)
			if ok and res and res.passed then
				text.Text = res.reward
						and string.format("⚡ First Light! +%d XP · ◆ +%d. Your next missions are on the board.", res.reward.xp, res.reward.coins)
					or "⚡ First Light! Your next missions are on the board."
			else
				text.Text = "⚡ It lit! The review server wants another look: open Brief below for details."
			end
			Kit.Button({
				Name = "QuickStartNext",
				Text = "Next mission ▶",
				Size = UDim2.fromOffset(130, 26),
				Position = UDim2.new(1, -140, 1, -34),
				Style = "good",
				Parent = card,
				TextSize = 12,
				ZIndex = 41,
				OnClick = function()
					if closeWindow then closeWindow() end
					if QuickStart.OpenMissions then QuickStart.OpenMissions() end
				end,
			})
			card.Size = UDim2.fromOffset(420, 110)
		end)
	end

	local function refresh()
		if self.won then return end
		local i = #STEPS + 1
		for n, step in ipairs(STEPS) do
			if not stepDone(step, s) then
				i = n
				break
			end
		end
		if i > #STEPS then
			if ledLit(s) then win() end
			return
		end
		if i ~= self.current then
			self.current = i
			show(i)
		end
	end

	-- the board has to be empty for the guided placement; offer to clear it once
	local empty = next(s.circuit.comps) == nil and next(s.circuit.wires) == nil
	if not empty then
		stepLabel.Text = "QUICK START"
		text.Text = "This bench already has parts on it. Clear it and build your first circuit step by step?"
		Kit.Button({
			Text = "Clear & start",
			Size = UDim2.fromOffset(110, 26),
			Position = UDim2.new(1, -120, 1, -34),
			Style = "good",
			Parent = card,
			TextSize = 12,
			ZIndex = 41,
			OnClick = function()
				s.op({ k = "clear" })
				self.current = 0
				refresh()
			end,
		})
	else
		refresh()
	end
	table.insert(
		self.conns,
		s.Changed:Connect(function(what)
			if what == "circuit" or what == "full" then
				-- markers live on editor buttons that a redraw may rebuild (PSU terminals); re-show the step
				self.current = 0
				task.defer(refresh)
			end
		end)
	)
	table.insert(
		self.conns,
		s.Updated:Connect(function()
			if not self.won and self.current > #STEPS - 1 then refresh() end
			if not self.won and stepDone(STEPS[#STEPS], s) and ledLit(s) then win() end
		end)
	)

	function self.Destroy()
		for _, c in ipairs(self.conns) do
			c:Disconnect()
		end
		clearMarkers()
		card:Destroy()
	end
	self.card = card
	return self
end

QuickStart.Confetti = confetti

return QuickStart
