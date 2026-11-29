-- CircuitVerse SolderStation UI: place parts, hold the iron on a joint (the SERVER times the hold),
-- feed solder with F / Space, inspect with the magnifier, rework with wick, then test the board.
-- Touch: hold a pad with one finger, tap "Feed solder" with another. Gamepad: select a pad, hold R2 to heat,
-- X feeds, Y rotates. Mouse: hold the button on a pad, F / Space feeds.
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Solder = require(OW.Simulation.SolderModel)
local Kit = require(script.Parent.Kit)
local State = require(script.Parent.Parent.Controllers.State)
local Platform = require(script.Parent.Parent.Controllers.Platform)
local T = Kit.Theme
local New = Kit.New

local SS = {}
SS.__index = SS
local CELL = 30

local STATE_STYLE = {
	unfinished = { Color3.fromRGB(196, 140, 80), "bare copper pad" },
	completed = { Color3.fromRGB(215, 220, 228), "shiny joint (not inspected)" },
	acceptable = { Color3.fromRGB(215, 225, 220), "acceptable" },
	needs_inspection = { Color3.fromRGB(150, 150, 140), "dull / suspicious joint" },
	failed = { Color3.fromRGB(150, 150, 140), "failed joint" },
}

function SS.new(parent, s, screen)
	local self = setmetatable({}, SS)
	self.s, self.screen = s, screen
	self.mode = "solder"
	self.rot = 0
	self.heating = nil
	self.inspected = false
	self.root = New("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = parent })
	local left = Kit.Panel({ Size = UDim2.new(0, 230, 1, 0), Position = UDim2.new(), AnchorPoint = Vector2.new(), Parent = self.root, Color = T.Bg })
	self.left = Kit.Scroll({ Size = UDim2.new(1, -8, 1, -8), Position = UDim2.fromOffset(4, 4), Parent = left, Gap = 5 })
	Kit.Pad(6).Parent = self.left
	local right =
		Kit.Panel({ Size = UDim2.new(0, 260, 1, 0), Position = UDim2.fromScale(1, 0), AnchorPoint = Vector2.new(1, 0), Parent = self.root, Color = T.Bg })
	self.right = right
	self.view = New(
		"Frame",
		{ Size = UDim2.new(1, -500, 1, 0), Position = UDim2.fromOffset(238, 0), BackgroundColor3 = Color3.fromRGB(30, 80, 100), Parent = self.root },
		{ Kit.Corner(10) }
	)
	-- right panel: iron controls
	Kit.Label({
		Text = "SOLDERING IRON",
		Font = T.FontBold,
		TextSize = 12,
		Color = T.Accent2,
		Size = UDim2.new(1, -20, 0, 20),
		Position = UDim2.fromOffset(10, 8),
		Parent = right,
	})
	self.tempLabel = Kit.Label({
		Text = "350 °C",
		Font = T.Mono,
		TextSize = 30,
		Color = Color3.fromRGB(251, 146, 60),
		Size = UDim2.new(1, -20, 0, 40),
		Position = UDim2.fromOffset(10, 30),
		Parent = right,
	})
	Kit.Button({
		Text = "−10",
		Size = UDim2.fromOffset(56, 30),
		Position = UDim2.fromOffset(10, 74),
		Style = "ghost",
		Parent = right,
		OnClick = function()
			self:Temp(-10)
		end,
	})
	Kit.Button({
		Text = "+10",
		Size = UDim2.fromOffset(56, 30),
		Position = UDim2.fromOffset(72, 74),
		Style = "ghost",
		Parent = right,
		OnClick = function()
			self:Temp(10)
		end,
	})
	Kit.Button({
		Text = "Clean tip",
		Size = UDim2.fromOffset(100, 30),
		Position = UDim2.fromOffset(140, 74),
		Style = "cyan",
		Parent = right,
		OnClick = function()
			self.s.op({ k = "solderClean" })
		end,
	})
	self.dirtLabel = Kit.Label({
		Text = "Tip: clean",
		TextSize = 12,
		Color = T.Subtext,
		Size = UDim2.new(1, -20, 0, 18),
		Position = UDim2.fromOffset(10, 108),
		Parent = right,
	})
	local modes = New(
		"Frame",
		{ Size = UDim2.new(1, -20, 0, 66), Position = UDim2.fromOffset(10, 132), BackgroundTransparency = 1, Parent = right },
		{ New("UIGridLayout", { CellSize = UDim2.fromOffset(115, 30), CellPadding = UDim2.fromOffset(6, 6) }) }
	)
	self.modeButtons = {}
	for _, m in ipairs({ { "solder", "🔥 Solder" }, { "place", "Place parts" }, { "wick", "Desolder (wick)" }, { "remove", "Remove part" } }) do
		self.modeButtons[m[1]] = Kit.Button({
			Text = m[2],
			Style = "ghost",
			Parent = modes,
			TextSize = 12,
			OnClick = function()
				self.mode = m[1]
				self:Render()
			end,
		})
	end
	Kit.Button({
		Text = "🔍 Inspect board",
		Size = UDim2.new(1, -20, 0, 32),
		Position = UDim2.fromOffset(10, 206),
		Style = "cyan",
		Parent = right,
		OnClick = function()
			local ok, found = self.s.op({ k = "inspect" })
			if ok then
				self.inspected = true
				State.Toast(found and found > 0 and "warn" or "good", "Inspection", (found or 0) .. " defect(s) found")
			end
		end,
	})
	Kit.Button({
		Text = "⚡ Test board",
		Size = UDim2.new(1, -20, 0, 32),
		Position = UDim2.fromOffset(10, 244),
		Style = "primary",
		Parent = right,
		OnClick = function()
			local ok, res = self.s.op({ k = "test" })
			if ok and res then
				local w = Kit.Window(screen, res.passed and "✓ Board passed" or "✗ Board failed", UDim2.fromOffset(460, 320))
				local sc = Kit.Scroll({ Parent = w.body, Gap = 4, ZIndex = 13 })
				Kit.Label({ Text = "Average joint quality: " .. res.quality .. "%", Font = T.FontBold, Parent = sc, Order = 0, ZIndex = 13 })
				for i, p in ipairs(res.problems) do
					Kit.Label({
						Text = "✗ " .. p,
						Color = T.Bad,
						Wrap = true,
						AutoY = true,
						Size = UDim2.new(1, -8, 0, 0),
						Order = i,
						Parent = sc,
						ZIndex = 13,
					})
				end
			end
		end,
	})
	self.info = Kit.Label({
		Text = "",
		TextSize = 12,
		Color = T.Subtext,
		Wrap = true,
		AlignY = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, -20, 1, -300),
		Position = UDim2.fromOffset(10, 290),
		Parent = right,
		Rich = true,
	})
	-- heat progress bar shown while holding
	self.heatBar = New(
		"Frame",
		{ Size = UDim2.fromOffset(160, 14), Position = UDim2.new(0.5, -80, 0, 10), BackgroundColor3 = T.Bg, Visible = false, ZIndex = 20, Parent = self.view },
		{ Kit.Corner(4) }
	)
	self.heatIdeal = New("Frame", {
		Size = UDim2.fromScale(0.3, 1),
		Position = UDim2.fromScale(0.25, 0),
		BackgroundColor3 = T.Good,
		BackgroundTransparency = 0.5,
		ZIndex = 20,
		Parent = self.heatBar,
	})
	self.heatFill = New(
		"Frame",
		{ Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.fromRGB(251, 146, 60), ZIndex = 21, Parent = self.heatBar },
		{ Kit.Corner(4) }
	)
	self.feedLabel = Kit.Label({
		Text = "",
		TextSize = 12,
		Font = T.FontBold,
		Size = UDim2.fromOffset(240, 18),
		Position = UDim2.new(0.5, -120, 0, 28),
		AlignX = Enum.TextXAlignment.Center,
		ZIndex = 21,
		Parent = self.view,
	})
	-- on-screen feed button (touch, VR, anyone without F / Space); shown while heating
	self.feedButton = Kit.Button({
		Name = "FeedButton",
		Text = "Feed solder",
		Style = "cyan",
		Size = UDim2.fromOffset(150, 44),
		Position = UDim2.new(0.5, -75, 0, 50),
		ZIndex = 22,
		Parent = self.view,
		OnClick = function()
			self:Feed()
		end,
	})
	self.feedButton.Visible = false
	self.inputConn = UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if (input.KeyCode == Enum.KeyCode.F or input.KeyCode == Enum.KeyCode.Space) and self.heating then
			self:Feed()
		elseif input.KeyCode == Enum.KeyCode.R then
			self.rot = (self.rot + 1) % 2
		end
	end)
	-- the press that started heating (mouse button, the finger on the pad, or R2) ends it; other fingers don't
	self.endConn = UserInputService.InputEnded:Connect(function(input)
		local h = self.heatInput
		if not (self.heating and h) then return end
		if input == h or (h.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType == h.UserInputType and input.KeyCode == h.KeyCode) then
			self:StopHeat()
		end
	end)
	self.casNames = { "CVSolderIron", "CVSolderFeed", "CVSolderRotate" }
	ContextActionService:BindAction("CVSolderIron", function(_, state, input)
		if state == Enum.UserInputState.Begin and self.selectedJoint and self.mode == "solder" then
			self.heatInput = input
			self:StartHeat(self.selectedJoint)
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.ButtonR2)
	ContextActionService:BindAction("CVSolderFeed", function(_, state)
		if state == Enum.UserInputState.Begin and self.heating then self:Feed() end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.ButtonX)
	ContextActionService:BindAction("CVSolderRotate", function(_, state)
		if state == Enum.UserInputState.Begin then self.rot = (self.rot + 1) % 2 end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.ButtonY)
	self:FromServer()
	return self
end

function SS:Feed()
	if not self.heating then return end
	local ok, amount = self.s.op({ k = "feed" })
	if ok then
		self.heating.feed = amount or (self.heating.feed + 0.25)
		self.feedLabel.Text = string.format("Solder fed: %.2f", self.heating.feed)
		self:Sound("feed")
	end
end

function SS:Sound(kind)
	if self.s.sound then self.s.sound(kind) end
end

function SS:Temp(d)
	local sess = self.s.state.solder
	if not sess then return end
	self.s.op({ k = "solderTemp", temp = sess.tipTemp + d })
end

function SS:FromServer()
	self.sess = self.s.state.solder
	self:Render()
end

function SS:StartHeat(jid)
	if self.heating then return end
	local ok = self.s.op({ k = "heatStart", joint = jid })
	if not ok then return end
	self.heating = { joint = jid, t0 = os.clock(), feed = 0 }
	self.heatBar.Visible = true
	self.feedButton.Visible = true
	local input = Platform.Input()
	self.feedLabel.Text = (input == "gamepad" and "Heating… X feeds solder, release R2 to finish")
		or (input == "mouse" and "Heating… press F / Space to feed solder, release to finish")
		or "Heating… tap Feed solder, lift your finger to finish"
	local flux = self.s.model and self.s.model:FindFirstChild("Flux", true)
	if flux then flux.Enabled = true end
	self:Sound("heat")
end

function SS:StopHeat()
	self.heating = nil
	self.heatInput = nil
	self.heatBar.Visible = false
	self.feedButton.Visible = false
	self.feedLabel.Text = ""
	local flux = self.s.model and self.s.model:FindFirstChild("Flux", true)
	if flux then flux.Enabled = false end
	local ok, res = self.s.op({ k = "heatStop" })
	if ok and res then
		local style = STATE_STYLE[res.state]
		State.Toast(
			res.state == "failed" and "error" or (res.state == "needs_inspection" and "warn" or "good"),
			"Joint " .. res.joint,
			string.format("Held %.1f s · %s", res.heat, style and style[2] or res.state)
		)
		self:Sound(res.state == "failed" and "fail" or "done")
	end
end

function SS:Live()
	if self.heating then
		local held = os.clock() - self.heating.t0
		local sess = self.sess
		local temp = sess and sess.tipTemp or 350
		local speed = math.clamp((temp - 200) / 150, 0.2, 2)
		local scale = (sess and sess.assist) and Solder.Params.assistScale or 1
		local lo, hi = Solder.Params.idealHeat[1] / scale / speed, Solder.Params.idealHeat[2] * scale / speed
		local maxT = hi * 1.8
		self.heatFill.Size = UDim2.fromScale(math.clamp(held / maxT, 0, 1), 1)
		self.heatIdeal.Position = UDim2.fromScale(lo / maxT, 0)
		self.heatIdeal.Size = UDim2.fromScale((hi - lo) / maxT, 1)
	end
end

function SS:Render()
	for _, c in ipairs(self.left:GetChildren()) do
		if c:IsA("GuiObject") then c:Destroy() end
	end
	for _, c in ipairs(self.view:GetChildren()) do
		if c:IsA("GuiObject") and c ~= self.heatBar and c ~= self.feedLabel then c:Destroy() end
	end
	for m, b in pairs(self.modeButtons) do
		b.BackgroundColor3 = self.mode == m and T.Accent or T.Panel2
	end
	local order = 0
	local function left(text, color)
		order += 1
		return Kit.Label({
			Text = text,
			TextSize = 12,
			Color = color or T.Text,
			Wrap = true,
			AutoY = true,
			Size = UDim2.new(1, -6, 0, 0),
			Order = order,
			Parent = self.left,
			Rich = true,
		})
	end
	left("<b>BOARDS</b>", T.Accent2)
	for id, tpl in pairs(Solder.Templates) do
		order += 1
		Kit.Button({
			Text = tpl.name,
			Size = UDim2.new(1, -6, 0, 28),
			Style = "ghost",
			Order = order,
			Parent = self.left,
			TextSize = 12,
			OnClick = function()
				self.s.op({ k = "solderNew", template = id })
			end,
		})
	end
	order += 1
	Kit.Button({
		Text = "From my manufactured PCB",
		Size = UDim2.new(1, -6, 0, 28),
		Style = "ghost",
		Order = order,
		Parent = self.left,
		TextSize = 12,
		OnClick = function()
			self.s.op({ k = "solderNew", template = "pcb" })
		end,
	})
	local sess = self.sess
	if not sess then
		left("Pick a board to start. Practice boards teach timing; repair boards hide faults for you to find.", T.Subtext)
		return
	end
	self.tempLabel.Text = sess.tipTemp .. " °C"
	self.dirtLabel.Text = string.format(
		"Tip: %s (%d%% oxidised)",
		sess.tipDirt > 0.4 and "dirty, clean it!" or (sess.tipDirt > 0.15 and "ok" or "clean"),
		math.floor(sess.tipDirt * 100)
	)
	left("<b>PARTS TRAY</b> (Place mode · R flips polarity)", T.Accent2)
	local ids = {}
	for id in pairs(sess.parts) do
		table.insert(ids, id)
	end
	table.sort(ids)
	for _, id in ipairs(ids) do
		local p = sess.parts[id]
		order += 1
		Kit.Button({
			Text = (p.placed and "✓ " or "○ ") .. id .. " " .. (p.label or "") .. (p.polar and " (polar)" or ""),
			Size = UDim2.new(1, -6, 0, 26),
			Style = self.selectedPart == id and "primary" or "ghost",
			Order = order,
			Parent = self.left,
			TextSize = 12,
			OnClick = function()
				if self.mode == "remove" then
					self.s.op({ k = "solderRemove", part = id })
				elseif not p.placed then
					self.s.op({ k = "solderPlace", part = id, rot = self.rot })
				end
			end,
		})
	end
	-- board drawing
	local board = New("Frame", {
		Size = UDim2.fromOffset(sess.w * CELL, sess.h * CELL),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Color3.fromRGB(20, 110, 50),
		Parent = self.view,
	}, { Kit.Corner(8), Kit.Stroke(Color3.fromRGB(220, 220, 190), 2) })
	Kit.Label({
		Text = sess.name,
		Font = T.FontBold,
		TextSize = 13,
		Color = Color3.fromRGB(230, 235, 220),
		Size = UDim2.fromOffset(300, 18),
		Position = UDim2.fromOffset(8, 4),
		Parent = board,
	})
	local counts = { unfinished = 0, completed = 0, acceptable = 0, needs_inspection = 0, failed = 0 }
	for _, id in ipairs(ids) do
		local p = sess.parts[id]
		if p.placed then
			local xs, ys = {}, {}
			for _, pin in ipairs(p.pins) do
				table.insert(xs, pin[1])
				table.insert(ys, pin[2])
			end
			local x0, x1 = math.min(table.unpack(xs)), math.max(table.unpack(xs))
			local y0, y1 = math.min(table.unpack(ys)), math.max(table.unpack(ys))
			local body = New("Frame", {
				Size = UDim2.fromOffset((x1 - x0) * CELL + 20, (y1 - y0) * CELL + 20),
				Position = UDim2.fromOffset(x0 * CELL + CELL / 2 - 10, y0 * CELL + CELL / 2 - 10),
				BackgroundColor3 = Color3.fromRGB(40, 40, 48),
				BackgroundTransparency = 0.25,
				ZIndex = 2,
				Parent = board,
			}, { Kit.Corner(6) })
			Kit.Label({
				Text = id .. (p.polar and p.rot ~= 0 and " ⟲" or ""),
				TextSize = 11,
				Font = T.FontBold,
				Color = p.polar and p.rot ~= 0 and T.Bad or Color3.fromRGB(230, 230, 230),
				Size = UDim2.fromOffset(60, 14),
				Position = UDim2.fromOffset(4, 2),
				ZIndex = 3,
				Parent = body,
			})
		end
	end
	for _, jid in ipairs(sess.order) do
		local j = sess.joints[jid]
		counts[j.state] = (counts[j.state] or 0) + 1
		local style = STATE_STYLE[j.state]
		local placed = sess.parts[j.part].placed
		local btn = New("TextButton", {
			Size = UDim2.fromOffset(18, 18),
			Position = UDim2.fromOffset(j.x * CELL + CELL / 2 - 9, j.y * CELL + CELL / 2 - 9),
			BackgroundColor3 = style[1],
			Text = "",
			AutoButtonColor = false,
			ZIndex = 4,
			Parent = board,
		}, { Kit.Corner(9) })
		if placed and j.state == "unfinished" then
			New(
				"Frame",
				{ Size = UDim2.fromOffset(4, 4), Position = UDim2.fromOffset(7, 7), BackgroundColor3 = Color3.fromRGB(190, 190, 195), ZIndex = 5, Parent = btn },
				{ Kit.Corner(2) }
			)
		end
		if j.inspected or j.state == "failed" then
			local ring = j.state == "acceptable" and T.Good or (j.state == "failed" and T.Bad or T.Warn)
			Kit.Stroke(ring, 2).Parent = btn
		end
		if j.bridge then
			New("Frame", {
				Size = UDim2.fromOffset(CELL, 6),
				Position = UDim2.fromOffset(9, 6),
				BackgroundColor3 = Color3.fromRGB(170, 170, 160),
				ZIndex = 3,
				Parent = btn,
			})
		end
		btn.MouseEnter:Connect(function()
			local txt = "<b>Joint " .. jid .. "</b>  (" .. j.part .. " pin " .. j.pin .. ")\nState: " .. style[2]
			if j.inspected then
				txt ..= string.format("\nQuality %d%%%s", j.quality, j.defect and ("\n⚠ " .. j.defect) or "")
			end
			self.info.Text = txt
		end)
		btn.SelectionGained:Connect(function()
			self.selectedJoint = jid
		end)
		btn.InputBegan:Connect(function(input)
			local t = input.UserInputType
			if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then return end
			if self.mode == "solder" then
				self.heatInput = input
				self:StartHeat(jid)
			elseif self.mode == "wick" then
				self.s.op({ k = "wick", joint = jid })
				self:Sound("wick")
			end
		end)
		btn.Activated:Connect(function(input)
			-- gamepad A / VR trigger on a pad: wick works on a click; soldering needs the hold (R2 or a press)
			if input and input.KeyCode == Enum.KeyCode.ButtonA and self.mode == "wick" then
				self.s.op({ k = "wick", joint = jid })
				self:Sound("wick")
			end
		end)
	end
	self.info.Text = string.format(
		"<b>%s</b>\nUnfinished %d · completed %d · acceptable %d\nNeeds inspection %d · failed %d\n%s\n\nHold the mouse on a pad to heat it, feed solder with F or Space, release when the bar is in the green zone (touch: tap Feed solder with a second finger; gamepad: select a pad, hold R2, X feeds).%s",
		sess.name,
		counts.unfinished,
		counts.completed,
		counts.acceptable,
		counts.needs_inspection,
		counts.failed,
		sess.tested and "<font color='#34D399'>✓ Board tested: " .. sess.quality .. "%</font>" or "",
		sess.assist and "\n<font color='#22D3EE'>Assist mode on: wider timing windows.</font>" or ""
	)
end

function SS:Destroy()
	if self.inputConn then self.inputConn:Disconnect() end
	if self.endConn then self.endConn:Disconnect() end
	for _, n in ipairs(self.casNames or {}) do
		ContextActionService:UnbindAction(n)
	end
	self.root:Destroy()
end

return SS
