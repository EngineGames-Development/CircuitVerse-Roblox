-- CircuitVerse CircuitEditor: interactive 2D breadboard + bench instruments.
-- The drawing is a view of the CircuitModel; every edit is sent to the server as an op and the
-- server's validated circuit comes back. The local BenchRunner simulates continuously so LEDs,
-- meters and the scope react in real time.
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Config = require(OW.Shared.Config)
local Registry = require(OW.Shared.ComponentRegistry)
local Model = require(OW.Simulation.CircuitModel)
local Kit = require(script.Parent.Kit)
local Platform = require(script.Parent.Parent.Controllers.Platform)
local T = Kit.Theme
local New = Kit.New

local Editor = {}
Editor.__index = Editor

local PITCH = 20
local COLS = Config.Breadboard.Columns

local function rowY(y: number): number
	if y == 0 then return 12 end
	if y == 1 then return 32 end
	if y <= 6 then return 64 + (y - 2) * PITCH end
	if y <= 11 then return 64 + 5 * PITCH + 18 + (y - 7) * PITCH end
	return 64 + 10 * PITCH + 18 + 12 + (y - 12) * PITCH
end
local function holePos(x: number, y: number): Vector2
	return Vector2.new(36 + (x - 1) * PITCH, rowY(y))
end
local BOARD_W = 36 + (COLS - 1) * PITCH + 36
local BOARD_H = rowY(13) + 22

function Editor.new(parent: Instance, session, screen: ScreenGui)
	local self = setmetatable({}, Editor)
	self.session = session
	self.screen = screen
	self.tool = "select"
	self.rot = 0
	self.wireColor = 1
	self.placeType = nil
	self.selected = nil
	self.wireStart = nil
	self.probe = { red = nil, black = nil, mode = "V" }
	self.scopeCh = { "", "" }
	self.root = New("Frame", { Name = "CircuitEditor", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = parent })
	self:BuildCatalog()
	self:BuildBoard()
	self:BuildInstruments()
	self:BuildToolbar()
	self:Redraw()
	self:Layout()
	self.platformConn = Platform.Changed:Connect(function()
		self:Layout()
		self:RefreshToolbar()
	end)
	return self
end

-- Desktop: parts list | board | instruments side by side. Compact screens (phones, small windows): the board
-- fills the window and the parts list and instruments slide in as drawers from the toolbar.
function Editor:Layout()
	local compact = Platform.Compact()
	self.compact = compact
	local cat, inst, area, bar = self.catalogPanel, self.instrumentsPanel, self.boardArea, self.toolbar
	if compact then
		area.Position = UDim2.fromOffset(0, 44)
		area.Size = UDim2.new(1, 0, 1, -48)
		bar.Position = UDim2.fromOffset(0, 0)
		bar.Size = UDim2.new(1, 0, 0, 40)
		cat.ZIndex, inst.ZIndex = 8, 8
		cat.Position, cat.Size = UDim2.fromOffset(0, 44), UDim2.new(0, 230, 1, -48)
		inst.Position, inst.Size = UDim2.new(1, 0, 0, 44), UDim2.new(0, 300, 1, -48)
		cat.Visible = self.drawer == "parts"
		inst.Visible = self.drawer == "meters"
	else
		area.Position = UDim2.fromOffset(218, 44)
		area.Size = UDim2.new(1, -520, 1, -48)
		bar.Position = UDim2.fromOffset(218, 0)
		bar.Size = UDim2.new(1, -520, 0, 40)
		cat.Position, cat.Size, cat.Visible, cat.ZIndex = UDim2.fromScale(0, 0), UDim2.new(0, 210, 1, 0), true, 1
		inst.Position, inst.Size, inst.Visible, inst.ZIndex = UDim2.fromScale(1, 0), UDim2.new(0, 290, 1, 0), true, 1
	end
	for _, b in ipairs(self.drawerButtons or {}) do
		b.Visible = compact
	end
	-- no hovering pointer or a small screen: start zoomed in so holes are big enough to tap
	if self.zoom == nil then self:SetZoom((Platform.Pointerless() or compact) and 1.6 or 1) end
end

function Editor:ToggleDrawer(which: string)
	self.drawer = self.drawer ~= which and which or nil
	self:Layout()
end

function Editor:SetZoom(z: number)
	z = math.clamp(z, 0.7, 2.4)
	self.zoom = z
	self.zoomScale.Scale = z
	local base = self.contentSize
	self.holder.CanvasSize = UDim2.fromOffset(base.X * z + 8, base.Y * z + 8)
	if self.zoomLabel then self.zoomLabel.Text = string.format("%d%%", math.floor(z * 100 + 0.5)) end
end

----------------------------------------------------------------- catalog (left)
function Editor:BuildCatalog()
	local panel = Kit.Panel({
		Name = "Catalog",
		Size = UDim2.new(0, 210, 1, 0),
		Position = UDim2.fromScale(0, 0),
		AnchorPoint = Vector2.new(0, 0),
		Parent = self.root,
		Color = T.Bg,
	})
	Kit.Label({
		Text = "COMPONENTS",
		Font = T.FontBold,
		TextSize = 12,
		Color = T.Subtext,
		Size = UDim2.new(1, -16, 0, 26),
		Position = UDim2.fromOffset(10, 4),
		Parent = panel,
	})
	local search =
		Kit.TextBox({ Placeholder = "Search parts…", Size = UDim2.new(1, -16, 0, 28), Position = UDim2.fromOffset(8, 30), Parent = panel, TextSize = 13 })
	local list = Kit.Scroll({ Size = UDim2.new(1, -8, 1, -66), Position = UDim2.fromOffset(4, 64), Parent = panel, Gap = 3 })
	self.catalogList = list
	self.catalogPanel = panel
	local function rebuild()
		for _, c in ipairs(list:GetChildren()) do
			if c:IsA("GuiObject") then c:Destroy() end
		end
		local q = string.lower(search.Text)
		local profile = self.session.profile()
		local order = 0
		-- a loaded puzzle limits the list to its parts, showing how many are left
		local puzzle = self.session.state.puzzle
		local left = {}
		if puzzle then
			local locked = {}
			for _, id in ipairs(puzzle.locked or {}) do
				locked[id] = true
			end
			for typeId, n in pairs(puzzle.parts) do
				left[typeId] = n
			end
			for id, c in pairs(self.session.circuit.comps) do
				if not locked[id] and left[c.type] then
					left[c.type] -= 1
				end
			end
		end
		for _, cat in ipairs(Registry.Categories) do
			local defs = Registry.ByCategory(cat.id)
			local shown = {}
			for _, def in ipairs(defs) do
				if (q == "" or string.find(string.lower(def.name), q, 1, true)) and (not puzzle or left[def.id]) then table.insert(shown, def) end
			end
			if #shown > 0 then
				order += 1
				Kit.Label({
					Text = string.upper(cat.name),
					TextSize = 11,
					Font = T.FontBold,
					Color = T.Accent2,
					Size = UDim2.new(1, -8, 0, 20),
					Order = order,
					Parent = list,
				})
				for _, def in ipairs(shown) do
					order += 1
					local sandbox = self.session.state.sandbox
					local count = profile and profile.inventory and profile.inventory[def.id] or 0
					local locked = not sandbox and profile and def.tier > profile.tier
					local isFixture = def.id == self.session.state.fixture
					local b = New(
						"TextButton",
						{ Size = UDim2.new(1, -8, 0, 30), BackgroundColor3 = T.Panel, AutoButtonColor = false, Text = "", LayoutOrder = order, Parent = list },
						{ Kit.Corner(6) }
					)
					New(
						"Frame",
						{ Size = UDim2.fromOffset(10, 10), Position = UDim2.fromOffset(8, 10), BackgroundColor3 = def.color, Parent = b },
						{ Kit.Corner(5) }
					)
					Kit.Label({
						Text = def.name,
						TextSize = 12,
						Size = UDim2.new(1, -70, 1, 0),
						Position = UDim2.fromOffset(24, 0),
						Parent = b,
						Truncate = true,
						Color = locked and T.Subtext or T.Text,
					})
					Kit.Label({
						Text = puzzle and ("×" .. math.max(0, left[def.id]))
							or locked and ("T" .. def.tier)
							or (sandbox and "∞" or (isFixture and "lab" or ("×" .. count))),
						TextSize = 11,
						Color = locked and T.Warn or T.Subtext,
						Size = UDim2.fromOffset(40, 30),
						Position = UDim2.new(1, -44, 0, 0),
						AlignX = Enum.TextXAlignment.Right,
						Parent = b,
					})
					b.MouseEnter:Connect(function()
						self:ShowTip(def.name, def.desc)
					end)
					b.MouseLeave:Connect(function()
						self:ShowTip(nil)
					end)
					b.Activated:Connect(function()
						Kit.Click()
						-- no hover on touch / gamepad: show the part's description on pick instead
						if Platform.Pointerless() then self:ShowTip(def.name, def.desc) end
						if self.compact and self.drawer == "parts" then self:ToggleDrawer("parts") end
						if def.offboard then
							self.session.op({ k = "place", type = def.id, x = 0, y = 0, rot = 0 })
						else
							self.placeType = def.id
							self:SetTool("place")
						end
					end)
				end
			end
		end
	end
	search:GetPropertyChangedSignal("Text"):Connect(rebuild)
	self.rebuildCatalog = rebuild
	rebuild()
end

----------------------------------------------------------------- breadboard (centre)
function Editor:BuildBoard()
	local area = New(
		"Frame",
		{ Name = "BoardArea", Size = UDim2.new(1, -520, 1, -48), Position = UDim2.fromOffset(218, 44), BackgroundTransparency = 1, Parent = self.root }
	)
	self.boardArea = area
	local holder = New("ScrollingFrame", {
		Name = "BoardScroll",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 5,
		CanvasSize = UDim2.fromOffset(BOARD_W + 20, BOARD_H + 190),
		ScrollingDirection = Enum.ScrollingDirection.XY,
		Parent = area,
	})
	-- everything on the board lives in one zoomable frame (layout offsets stay unscaled, UIScale zooms them)
	self.contentSize = Vector2.new(BOARD_W + 20, BOARD_H + 190)
	local content = New("Frame", {
		Name = "Content",
		Size = UDim2.fromOffset(self.contentSize.X, self.contentSize.Y),
		BackgroundTransparency = 1,
		Parent = holder,
	})
	self.zoomScale = Instance.new("UIScale")
	self.zoomScale.Parent = content
	self.content = content
	local board = New("Frame", {
		Name = "Board",
		Size = UDim2.fromOffset(BOARD_W, BOARD_H),
		Position = UDim2.fromOffset(4, 4),
		BackgroundColor3 = Color3.fromRGB(238, 236, 228),
		Parent = content,
	}, { Kit.Corner(10) })
	self.board = board
	-- rails stripes
	for _, y in ipairs({ 0, 1, 12, 13 }) do
		local isPlus = y == 1 or y == 12
		New("Frame", {
			Size = UDim2.new(1, -40, 0, 2),
			Position = UDim2.fromOffset(20, rowY(y) + (y <= 1 and -10 or 10)),
			BorderSizePixel = 0,
			BackgroundColor3 = isPlus and Color3.fromRGB(220, 38, 38) or Color3.fromRGB(37, 99, 235),
			Parent = board,
		})
		Kit.Label({
			Text = isPlus and "+" or "−",
			TextSize = 14,
			Font = T.FontBold,
			Color = isPlus and Color3.fromRGB(220, 38, 38) or Color3.fromRGB(37, 99, 235),
			Size = UDim2.fromOffset(14, 14),
			Position = UDim2.fromOffset(4, rowY(y) - 7),
			Parent = board,
		})
	end
	New("Frame", {
		Size = UDim2.new(1, -30, 0, 10),
		Position = UDim2.fromOffset(15, rowY(6) + 13),
		BackgroundColor3 = Color3.fromRGB(214, 211, 202),
		BorderSizePixel = 0,
		Parent = board,
	})
	for y = 2, 11 do
		Kit.Label({
			Text = Model.RowName(y),
			TextSize = 10,
			Color = Color3.fromRGB(140, 140, 150),
			Size = UDim2.fromOffset(12, 12),
			Position = UDim2.fromOffset(12, rowY(y) - 6),
			Parent = board,
		})
	end
	for x = 1, COLS, 5 do
		Kit.Label({
			Text = tostring(x),
			TextSize = 10,
			Color = Color3.fromRGB(140, 140, 150),
			Size = UDim2.fromOffset(16, 12),
			Position = UDim2.fromOffset(holePos(x, 2).X - 8, rowY(2) - 18),
			Parent = board,
		})
	end
	-- holes
	self.holes = {}
	for x = 1, COLS do
		for y = 0, 13 do
			local p = holePos(x, y)
			local h = New("TextButton", {
				Name = x .. "," .. y,
				Size = UDim2.fromOffset(9, 9),
				Position = UDim2.fromOffset(p.X - 4.5, p.Y - 4.5),
				BackgroundColor3 = Color3.fromRGB(60, 60, 66),
				Text = "",
				AutoButtonColor = false,
				ZIndex = 2,
				Parent = board,
			}, { Kit.Corner(2) })
			local key = x .. "," .. y
			self.holes[key] = h
			h.Selectable = false
			-- the visible hole is 9 px; the tap / click / gamepad target is a transparent 18 px pad around it
			local pad = New("TextButton", {
				Name = "Pad",
				Size = UDim2.fromOffset(18, 18),
				Position = UDim2.fromOffset(-4.5, -4.5),
				BackgroundTransparency = 1,
				Text = "",
				ZIndex = 2,
				Parent = h,
			})
			pad.MouseEnter:Connect(function()
				self:Hover(key)
			end)
			pad.MouseLeave:Connect(function()
				if self.hoverKey == key and not Platform.Pointerless() then self:Hover(nil) end
			end)
			pad.SelectionGained:Connect(function()
				-- gamepad: selecting a hole already shows the preview, so one press of A places
				self.previewKey = key
				self:Hover(key)
			end)
			pad.Activated:Connect(function()
				self:ClickPoint(key)
			end)
		end
	end
	-- layers
	self.compLayer = New("Frame", { Name = "Comps", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 3, Parent = board })
	self.wireLayer = New("Frame", { Name = "Wires", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 4, Parent = content })
	self.ghostLayer = New("Frame", { Name = "Ghost", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 6, Parent = board })
	-- off-board terminals strip under the breadboard (PSU, function generator, computing board pins)
	local strip = New("Frame", {
		Name = "Terminals",
		Size = UDim2.fromOffset(BOARD_W, 170),
		Position = UDim2.fromOffset(4, BOARD_H + 14),
		BackgroundColor3 = T.Panel2,
		Parent = content,
	}, { Kit.Corner(10) })
	self.terminalStrip = strip
	self.holder = holder
	-- zoom control (bottom right of the board area)
	local zoom = New("Frame", {
		Name = "Zoom",
		Size = UDim2.fromOffset(132, 36),
		Position = UDim2.new(1, -8, 1, -8),
		AnchorPoint = Vector2.new(1, 1),
		BackgroundColor3 = T.Panel2,
		ZIndex = 7,
		Parent = area,
	}, { Kit.Corner(8) })
	Kit.Button({
		Name = "ZoomOut",
		Text = "−",
		Size = UDim2.fromOffset(36, 30),
		Position = UDim2.fromOffset(3, 3),
		Style = "ghost",
		Parent = zoom,
		ZIndex = 8,
		TextSize = 18,
		OnClick = function()
			self:SetZoom(self.zoom - 0.2)
		end,
	})
	self.zoomLabel = Kit.Label({
		Text = "100%",
		TextSize = 12,
		Size = UDim2.fromOffset(52, 36),
		Position = UDim2.fromOffset(40, 0),
		AlignX = Enum.TextXAlignment.Center,
		Parent = zoom,
		ZIndex = 8,
	})
	Kit.Button({
		Name = "ZoomIn",
		Text = "+",
		Size = UDim2.fromOffset(36, 30),
		Position = UDim2.fromOffset(93, 3),
		Style = "ghost",
		Parent = zoom,
		ZIndex = 8,
		TextSize = 18,
		OnClick = function()
			self:SetZoom(self.zoom + 0.2)
		end,
	})
	self.pointButtons = {}
end

function Editor:PointScreenPos(key: string): Vector2?
	local x, y = Model.ParseHole(key)
	if x and y then
		local p = holePos(x, y)
		return Vector2.new(p.X + 4, p.Y + 4)
	end
	local b = self.pointButtons[key]
	if b then return Vector2.new(b.Position.X.Offset + b.Size.X.Offset / 2 + 4, b.Position.Y.Offset + b.Size.Y.Offset / 2 + BOARD_H + 14 + 4) end
	return nil
end

function Editor:BuildTerminals()
	local strip = self.terminalStrip
	for _, c in ipairs(strip:GetChildren()) do
		if not c:IsA("UICorner") then c:Destroy() end
	end
	self.pointButtons = {}
	local function term(key, label, x, y, color)
		local b = New("TextButton", {
			Name = key,
			Size = UDim2.fromOffset(44, 22),
			Position = UDim2.fromOffset(x, y),
			BackgroundColor3 = color or T.Panel,
			Text = label,
			TextSize = 11,
			Font = T.FontBold,
			TextColor3 = Color3.new(1, 1, 1),
			AutoButtonColor = false,
			Parent = strip,
		}, { Kit.Corner(4) })
		b.Activated:Connect(function()
			self:ClickPoint(key)
		end)
		b.MouseEnter:Connect(function()
			self:Hover(key)
		end)
		b.MouseLeave:Connect(function()
			self:Hover(nil)
		end)
		self.pointButtons[key] = b
	end
	Kit.Label({
		Text = "BENCH PSU",
		TextSize = 10,
		Font = T.FontBold,
		Color = T.Subtext,
		Size = UDim2.fromOffset(100, 14),
		Position = UDim2.fromOffset(10, 6),
		Parent = strip,
	})
	term("PSU:+", "PSU +", 10, 22, Color3.fromRGB(185, 28, 28))
	term("PSU:-", "PSU −", 58, 22, Color3.fromRGB(30, 30, 34))
	Kit.Label({
		Text = "FUNC GEN",
		TextSize = 10,
		Font = T.FontBold,
		Color = T.Subtext,
		Size = UDim2.fromOffset(100, 14),
		Position = UDim2.fromOffset(10, 52),
		Parent = strip,
	})
	term("GEN:OUT", "OUT", 10, 68, Color3.fromRGB(161, 98, 7))
	term("GEN:GND", "GND", 58, 68, Color3.fromRGB(30, 30, 34))
	-- computing board header
	local board
	for _, c in pairs(self.session.circuit.comps) do
		if Registry.Get(c.type).offboard then board = c end
	end
	if board then
		local def = Registry.Get(board.type)
		Kit.Label({
			Text = string.upper(def.name),
			TextSize = 10,
			Font = T.FontBold,
			Color = T.Accent2,
			Size = UDim2.fromOffset(300, 14),
			Position = UDim2.fromOffset(120, 6),
			Parent = strip,
		})
		local x0, y0, perRow = 120, 22, 12
		for i, p in ipairs(def.pins) do
			local col, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
			local isPower = not p.gpio
			term(
				board.id .. ":" .. p.name,
				p.name,
				x0 + col * 48,
				y0 + row * 28,
				isPower and (p.name == "GND" and Color3.fromRGB(30, 30, 34) or Color3.fromRGB(185, 28, 28)) or def.color
			)
		end
	else
		Kit.Label({
			Text = "No computing board: add one from 'Computing Boards' to program this bench.",
			TextSize = 12,
			Color = T.Subtext,
			Wrap = true,
			Size = UDim2.fromOffset(500, 40),
			Position = UDim2.fromOffset(120, 22),
			Parent = strip,
		})
	end
end

----------------------------------------------------------------- instruments (right)
function Editor:BuildInstruments()
	local panel = Kit.Panel({
		Name = "Instruments",
		Size = UDim2.new(0, 290, 1, 0),
		Position = UDim2.fromScale(1, 0),
		AnchorPoint = Vector2.new(1, 0),
		Parent = self.root,
		Color = T.Bg,
	})
	self.instrumentsPanel = panel
	local scroll = Kit.Scroll({ Size = UDim2.new(1, -8, 1, -8), Position = UDim2.fromOffset(4, 4), Parent = panel, Gap = 8 })
	Kit.Pad(6).Parent = scroll
	local function section(title, h, order)
		local f = Kit.Panel({ Size = UDim2.new(1, -4, 0, h), Position = UDim2.new(), AnchorPoint = Vector2.new(), Parent = scroll, Color = T.Panel })
		f.LayoutOrder = order
		Kit.Label({
			Text = title,
			Font = T.FontBold,
			TextSize = 12,
			Color = T.Accent2,
			Size = UDim2.new(1, -16, 0, 22),
			Position = UDim2.fromOffset(10, 4),
			Parent = f,
		})
		return f
	end
	-- multimeter
	local mm = section("MULTIMETER", 132, 1)
	local display = New(
		"Frame",
		{ Size = UDim2.new(1, -20, 0, 46), Position = UDim2.fromOffset(10, 28), BackgroundColor3 = Color3.fromRGB(160, 182, 150), Parent = mm },
		{ Kit.Corner(6) }
	)
	self.meterText = Kit.Label({
		Text = "-- . --",
		Font = T.Mono,
		TextSize = 28,
		Color = Color3.fromRGB(20, 24, 20),
		AlignX = Enum.TextXAlignment.Right,
		Size = UDim2.new(1, -16, 1, 0),
		Position = UDim2.fromOffset(8, 0),
		Parent = display,
	})
	self.meterHint = Kit.Label({
		Text = "Probe tool: click a red point, then a black point",
		TextSize = 11,
		Color = T.Subtext,
		Size = UDim2.new(1, -20, 0, 16),
		Position = UDim2.fromOffset(10, 78),
		Parent = mm,
	})
	local modes = New(
		"Frame",
		{ Size = UDim2.new(1, -20, 0, 26), Position = UDim2.fromOffset(10, 98), BackgroundTransparency = 1, Parent = mm },
		{ Kit.List(Enum.FillDirection.Horizontal, 4) }
	)
	self.modeButtons = {}
	for i, m in ipairs({ { "V", "V⎓" }, { "A", "A" }, { "R", "Ω" }, { "C", "•)))" } }) do
		local b = Kit.Button({
			Text = m[2],
			Size = UDim2.fromOffset(58, 26),
			Style = "ghost",
			Order = i,
			Parent = modes,
			TextSize = 13,
			OnClick = function()
				self.probe.mode = m[1]
				self:SetTool("probe")
				self:UpdateMeter()
			end,
		})
		self.modeButtons[m[1]] = b
	end
	-- power supply
	local psu = section("BENCH POWER SUPPLY", 118, 2)
	self.psuReadout = Kit.Label({
		Text = "",
		Font = T.Mono,
		TextSize = 15,
		Color = T.Good,
		Size = UDim2.new(1, -20, 0, 20),
		Position = UDim2.fromOffset(10, 26),
		Parent = psu,
	})
	local vBox = Kit.TextBox({
		Text = tostring(self.session.circuit.bench.psuVoltage),
		Size = UDim2.fromOffset(70, 26),
		Position = UDim2.fromOffset(10, 52),
		Parent = psu,
		Mono = true,
	})
	Kit.Label({ Text = "V", Size = UDim2.fromOffset(14, 26), Position = UDim2.fromOffset(84, 52), Parent = psu, Color = T.Subtext })
	local iBox = Kit.TextBox({
		Text = tostring(self.session.circuit.bench.psuCurrentLimit),
		Size = UDim2.fromOffset(70, 26),
		Position = UDim2.fromOffset(104, 52),
		Parent = psu,
		Mono = true,
	})
	Kit.Label({ Text = "A max", Size = UDim2.fromOffset(40, 26), Position = UDim2.fromOffset(178, 52), Parent = psu, Color = T.Subtext, TextSize = 12 })
	local function applyPsu()
		self.session.op({ k = "bench", settings = { psuVoltage = tonumber(vBox.Text) or 5, psuCurrentLimit = tonumber(iBox.Text) or 1 } })
	end
	vBox.FocusLost:Connect(applyPsu)
	iBox.FocusLost:Connect(applyPsu)
	self.psuToggle = Kit.Button({
		Text = "OUTPUT ON",
		Size = UDim2.new(1, -20, 0, 28),
		Position = UDim2.fromOffset(10, 84),
		Style = "good",
		Parent = psu,
		OnClick = function()
			self.session.op({ k = "bench", settings = { psuOn = not self.session.circuit.bench.psuOn } })
		end,
	})
	self.vBox, self.iBox = vBox, iBox
	-- function generator
	local gen = section("FUNCTION GENERATOR", 118, 3)
	local wave = Kit.Button({ Text = "square", Size = UDim2.fromOffset(80, 26), Position = UDim2.fromOffset(10, 28), Style = "ghost", Parent = gen })
	local fBox = Kit.TextBox({ Text = "1", Size = UDim2.fromOffset(52, 26), Position = UDim2.fromOffset(96, 28), Parent = gen, Mono = true })
	Kit.Label({ Text = "Hz", Size = UDim2.fromOffset(20, 26), Position = UDim2.fromOffset(152, 28), Parent = gen, Color = T.Subtext, TextSize = 12 })
	local aBox = Kit.TextBox({ Text = "5", Size = UDim2.fromOffset(44, 26), Position = UDim2.fromOffset(176, 28), Parent = gen, Mono = true })
	Kit.Label({ Text = "Vpp", Size = UDim2.fromOffset(30, 26), Position = UDim2.fromOffset(224, 28), Parent = gen, Color = T.Subtext, TextSize = 12 })
	local oBox = Kit.TextBox({ Text = "0", Size = UDim2.fromOffset(52, 26), Position = UDim2.fromOffset(10, 58), Parent = gen, Mono = true })
	Kit.Label({ Text = "V offset", Size = UDim2.fromOffset(60, 26), Position = UDim2.fromOffset(66, 58), Parent = gen, Color = T.Subtext, TextSize = 12 })
	local waves = { "square", "sine", "triangle" }
	local function applyGen(extra)
		local s = { genWave = wave.Text, genFreq = tonumber(fBox.Text) or 1, genAmp = tonumber(aBox.Text) or 5, genOffset = tonumber(oBox.Text) or 0 }
		for k, v in pairs(extra or {}) do
			s[k] = v
		end
		self.session.op({ k = "bench", settings = s })
	end
	wave.Activated:Connect(function()
		wave.Text = waves[(table.find(waves, wave.Text) % 3) + 1]
		applyGen()
	end)
	for _, b in ipairs({ fBox, aBox, oBox }) do
		b.FocusLost:Connect(function()
			applyGen()
		end)
	end
	self.genToggle = Kit.Button({
		Text = "OFF",
		Size = UDim2.new(1, -20, 0, 26),
		Position = UDim2.fromOffset(10, 88),
		Style = "ghost",
		Parent = gen,
		OnClick = function()
			applyGen({ genOn = not self.session.circuit.bench.genOn })
		end,
	})
	-- oscilloscope
	local scope = section("OSCILLOSCOPE", 236, 4)
	local screenF = New("Frame", {
		Name = "Screen",
		Size = UDim2.new(1, -20, 0, 150),
		Position = UDim2.fromOffset(10, 28),
		BackgroundColor3 = Color3.fromRGB(6, 12, 10),
		ClipsDescendants = true,
		Parent = scope,
	}, { Kit.Corner(6) })
	for i = 1, 4 do
		New("Frame", {
			Size = UDim2.new(1, 0, 0, 1),
			Position = UDim2.fromScale(0, i / 5),
			BackgroundColor3 = Color3.fromRGB(30, 50, 40),
			BorderSizePixel = 0,
			Parent = screenF,
		})
	end
	for i = 1, 7 do
		New("Frame", {
			Size = UDim2.new(0, 1, 1, 0),
			Position = UDim2.fromScale(i / 8, 0),
			BackgroundColor3 = Color3.fromRGB(30, 50, 40),
			BorderSizePixel = 0,
			Parent = screenF,
		})
	end
	self.scopeScreen = screenF
	self.scopeLines = { {}, {} }
	for ch = 1, 2 do
		for i = 1, 80 do
			self.scopeLines[ch][i] = New("Frame", {
				Size = UDim2.fromOffset(4, 2),
				BackgroundColor3 = ch == 1 and Color3.fromRGB(250, 204, 21) or Color3.fromRGB(34, 211, 238),
				BorderSizePixel = 0,
				Visible = false,
				Parent = screenF,
			})
		end
	end
	self.scopeInfo = Kit.Label({
		Text = "CH1 —   CH2 —   1 V/div · 0.25 s/div",
		TextSize = 11,
		Font = T.Mono,
		Color = T.Subtext,
		Size = UDim2.new(1, -20, 0, 16),
		Position = UDim2.fromOffset(10, 180),
		Parent = scope,
	})
	self.scopeScale = 1
	local chRow = New(
		"Frame",
		{ Size = UDim2.new(1, -20, 0, 26), Position = UDim2.fromOffset(10, 200), BackgroundTransparency = 1, Parent = scope },
		{ Kit.List(Enum.FillDirection.Horizontal, 4) }
	)
	Kit.Button({
		Text = "Probe CH1",
		Size = UDim2.fromOffset(78, 26),
		Style = "ghost",
		Order = 1,
		Parent = chRow,
		TextSize = 12,
		OnClick = function()
			self:SetTool("scope1")
		end,
	})
	Kit.Button({
		Text = "Probe CH2",
		Size = UDim2.fromOffset(78, 26),
		Style = "ghost",
		Order = 2,
		Parent = chRow,
		TextSize = 12,
		OnClick = function()
			self:SetTool("scope2")
		end,
	})
	Kit.Button({
		Text = "V/div",
		Size = UDim2.fromOffset(54, 26),
		Style = "ghost",
		Order = 3,
		Parent = chRow,
		TextSize = 12,
		OnClick = function()
			local scales = { 0.2, 0.5, 1, 2, 5 }
			self.scopeScale = scales[(table.find(scales, self.scopeScale) or 3) % #scales + 1]
		end,
	})
	-- diagnostics
	local diag = section("DIAGNOSTICS", 170, 5)
	self.diagList = Kit.Scroll({ Size = UDim2.new(1, -16, 1, -30), Position = UDim2.fromOffset(8, 26), Parent = diag, Gap = 3 })
	-- inspector
	local insp = section("INSPECTOR", 170, 0)
	self.inspector = insp
	self.inspBody = New(
		"Frame",
		{ Size = UDim2.new(1, -16, 1, -30), Position = UDim2.fromOffset(8, 26), BackgroundTransparency = 1, Parent = insp },
		{ Kit.List(nil, 4) }
	)
	self.tipLabel = Kit.Label({
		Text = "",
		TextSize = 12,
		Color = T.Subtext,
		Wrap = true,
		Size = UDim2.new(1, -16, 0, 0),
		AutoY = true,
		Parent = self.inspBody,
		Order = 99,
	})
end

function Editor:ShowTip(title, text)
	if not title then
		self.tipLabel.Text = ""
		return
	end
	self.tipLabel.Text = "<b>" .. title .. "</b>\n" .. (text or "")
	self.tipLabel.RichText = true
end

----------------------------------------------------------------- toolbar (top)
function Editor:BuildToolbar()
	-- scrolls sideways when it doesn't fit (compact screens)
	local bar = New("ScrollingFrame", {
		Name = "Toolbar",
		Size = UDim2.new(1, -520, 0, 40),
		Position = UDim2.fromOffset(218, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollingDirection = Enum.ScrollingDirection.X,
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		CanvasSize = UDim2.new(),
		Parent = self.root,
	}, { Kit.List(Enum.FillDirection.Horizontal, 5) })
	self.toolbar = bar
	self.drawerButtons = {}
	for i, d in ipairs({ { "parts", "☰ Parts" }, { "meters", "Meters ▸" } }) do
		local b = Kit.Button({
			Name = "Drawer_" .. d[1],
			Text = d[2],
			Size = UDim2.fromOffset(84, 34),
			Style = "cyan",
			Order = -10 + i,
			Parent = bar,
			TextSize = 13,
			OnClick = function()
				self:ToggleDrawer(d[1])
			end,
		})
		b.Visible = false
		table.insert(self.drawerButtons, b)
	end
	self.toolButtons = {}
	local tools = { { "select", "Select" }, { "wire", "Wire" }, { "probe", "Probe" }, { "delete", "Delete" } }
	for i, t in ipairs(tools) do
		self.toolButtons[t[1]] = Kit.Button({
			Text = t[2],
			Size = UDim2.fromOffset(72, 34),
			Style = "ghost",
			Order = i,
			Parent = bar,
			TextSize = 13,
			OnClick = function()
				self:SetTool(t[1])
			end,
		})
	end
	Kit.Button({
		Name = "RotateButton",
		Text = "⟳ Rotate",
		Size = UDim2.fromOffset(96, 34),
		Style = "ghost",
		Order = 5,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			self:Rotate()
		end,
	})
	local colorRow = New(
		"Frame",
		{ Size = UDim2.fromOffset(8 * 22, 34), BackgroundTransparency = 1, LayoutOrder = 6, Parent = bar },
		{ Kit.List(Enum.FillDirection.Horizontal, 2) }
	)
	self.colorButtons = {}
	for i, wc in ipairs(Config.WireColors) do
		local b = New(
			"TextButton",
			{ Size = UDim2.fromOffset(20, 34), BackgroundColor3 = wc.color, Text = "", AutoButtonColor = false, LayoutOrder = i, Parent = colorRow },
			{ Kit.Corner(4) }
		)
		b.Activated:Connect(function()
			self.wireColor = i
			self:SetTool("wire")
			self:RefreshToolbar()
		end)
		self.colorButtons[i] = b
	end
	self.runButton = Kit.Button({
		Text = "❚❚ Pause",
		Size = UDim2.fromOffset(86, 34),
		Style = "cyan",
		Order = 7,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			self.session.runner.running = not self.session.runner.running
			self:RefreshToolbar()
		end,
	})
	Kit.Button({
		Text = "Clear",
		Size = UDim2.fromOffset(60, 34),
		Style = "danger",
		Order = 8,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			Kit.Confirm(self.screen, "Clear bench?", "Remove every component and wire from this bench? Parts go back to your inventory.", function()
				self.session.op({ k = "clear" })
			end, "Clear")
		end,
	})
	self.status = Kit.Label({ Text = "", TextSize = 12, Color = T.Subtext, Size = UDim2.fromOffset(280, 34), Order = 9, Parent = bar })
	-- gamepad: Y rotates, X deletes, L1 / R1 zoom (keyboard shortcuts below; everything also has a button)
	self.casNames = { "CVEditorRotate", "CVEditorDelete", "CVEditorZoom" }
	ContextActionService:BindAction("CVEditorRotate", function(_, state)
		if state == Enum.UserInputState.Begin then self:Rotate() end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.ButtonY)
	ContextActionService:BindAction("CVEditorDelete", function(_, state)
		if state == Enum.UserInputState.Begin then
			if self.selected then
				self:DeleteSelected()
			else
				self:SetTool("delete")
			end
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.ButtonX)
	ContextActionService:BindAction("CVEditorZoom", function(_, state, input)
		if state == Enum.UserInputState.Begin then self:SetZoom(self.zoom + (input.KeyCode == Enum.KeyCode.ButtonR1 and 0.2 or -0.2)) end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.ButtonR1, Enum.KeyCode.ButtonL1)
	self.inputConn = UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.R then
			self:Rotate()
		elseif input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.Q then
			self:SetTool("select")
		elseif input.KeyCode == Enum.KeyCode.W then
			self:SetTool("wire")
		elseif input.KeyCode == Enum.KeyCode.Delete or input.KeyCode == Enum.KeyCode.X then
			if self.selected then
				self:DeleteSelected()
			else
				self:SetTool("delete")
			end
		end
	end)
	self:RefreshToolbar()
end

function Editor:RefreshToolbar()
	for id, b in pairs(self.toolButtons) do
		b.BackgroundColor3 = (self.tool == id or (id == "probe" and string.sub(self.tool, 1, 5) == "scope")) and T.Accent or T.Panel2
	end
	for i, b in ipairs(self.colorButtons) do
		local s = b:FindFirstChildOfClass("UIStroke") or Kit.Stroke(Color3.new(1, 1, 1), 2)
		s.Parent = b
		s.Enabled = i == self.wireColor
	end
	for m, b in pairs(self.modeButtons or {}) do
		b.BackgroundColor3 = self.probe.mode == m and T.Accent or T.Panel2
	end
	self.runButton.Text = self.session.runner.running and "❚❚ Pause" or "▶ Run"
	-- hints in the player's own input language
	local input = Platform.Input()
	local verb = (input == "touch" and "Tap") or (input == "gamepad" and "Select (A)") or "Click"
	local rotate = (input == "touch" and "⟳ rotates") or (input == "gamepad" and "Y rotates") or "R rotates"
	local hints = {
		select = verb .. " a part to inspect · press buttons in the inspector",
		place = verb .. " a hole to place " .. (self.placeType and Registry.Get(self.placeType).name or "") .. " · " .. rotate,
		wire = verb .. " the start point, then the end point",
		probe = verb .. " the red probe point, then the black one",
		delete = verb .. " a part or a wire end to remove it",
		scope1 = verb .. " a hole or terminal for CH1",
		scope2 = verb .. " a hole or terminal for CH2",
	}
	self.status.Text = hints[self.tool] or ""
end

function Editor:SetTool(tool)
	self.tool = tool
	self.wireStart = nil
	self.previewKey = nil
	if tool ~= "place" then self.placeType = tool == "place" and self.placeType or nil end
	if tool == "probe" then
		self.probe.red, self.probe.black = nil, nil
	end
	self:ClearGhost()
	self:RefreshToolbar()
end

function Editor:Rotate()
	if self.tool == "place" then
		self.rot = (self.rot + 1) % 4
		if self.hoverKey then self:Hover(self.hoverKey) end
	elseif self.selected then
		local c = self.session.circuit.comps[self.selected]
		if c then self.session.op({ k = "move", id = c.id, x = c.x, y = c.y, rot = (c.rot + (Registry.Get(c.type).straddle and 2 or 1)) % 4 }) end
	end
end

function Editor:DeleteSelected()
	if self.selected then
		self.session.op({ k = "remove", id = self.selected })
		self.selected = nil
	end
end

----------------------------------------------------------------- interaction
function Editor:ClearGhost()
	for _, c in ipairs(self.ghostLayer:GetChildren()) do
		c:Destroy()
	end
	for _, h in pairs(self.holes) do
		h.BackgroundColor3 = Color3.fromRGB(60, 60, 66)
	end
end

function Editor:Hover(key)
	self.hoverKey = key
	self:ClearGhost()
	if not key then return end
	local circuit = self.session.circuit
	if self.tool == "place" and self.placeType then
		local x, y = Model.ParseHole(key)
		if not x then return end
		local ok, err = Model.ValidatePlacement(circuit, self.placeType, x, y, self.rot)
		local probe = { id = "?", type = self.placeType, x = x, y = y, rot = self.rot, props = {} }
		for _, pp in ipairs(Model.PinPoints(probe)) do
			local h = self.holes[pp.key]
			if h then h.BackgroundColor3 = ok and T.Good or T.Bad end
		end
		self.status.Text = ok and ("Place " .. Registry.Get(self.placeType).name .. " here") or err
		return
	end
	-- connectivity highlight: every hole electrically tied to the hovered point
	local nets = self.session.runner.solver.nets
	local net = nets and nets.netOf(key)
	if net then
		local strips = {}
		for _, s in ipairs(nets.nets[net].strips) do
			strips[s] = true
		end
		for hk, h in pairs(self.holes) do
			local hx, hy = Model.ParseHole(hk)
			if strips[Model.StripOf(hx, hy)] then h.BackgroundColor3 = T.Accent2 end
		end
		local v = self.session.runner.solver:VoltageAt(key)
		self.status.Text = Model.DescribePoint(key, circuit) .. (v and string.format("  ·  %.2f V", v) or "")
	end
end

function Editor:ClickPoint(key: string)
	local circuit = self.session.circuit
	local tool = self.tool
	if tool == "place" and self.placeType then
		local x, y = Model.ParseHole(key)
		-- without a hovering pointer, the first tap previews (ghost + fit check) and a second tap on the same hole
		-- places. Tracked apart from hover: touch screens can fire MouseEnter on the tap itself.
		if x and Platform.Pointerless() and self.previewKey ~= key then
			self.previewKey = key
			self:Hover(key)
			self.status.Text = self.status.Text .. "  ·  tap again to place"
			return
		end
		self.previewKey = nil
		if x then self.session.op({ k = "place", type = self.placeType, x = x, y = y, rot = self.rot }) end
	elseif tool == "wire" then
		if not self.wireStart then
			self.wireStart = key
			local h = self.holes[key] or self.pointButtons[key]
			if h then h.BackgroundColor3 = Config.WireColors[self.wireColor].color end
			self.status.Text = "From " .. Model.DescribePoint(key, circuit) .. " → click the end point"
		else
			local a = self.wireStart
			self.wireStart = nil
			if a ~= key then self.session.op({ k = "wire", a = a, b = key, color = self.wireColor }) end
		end
	elseif tool == "probe" then
		if not self.probe.red or self.probe.black then
			self.probe.red, self.probe.black = key, nil
		else
			self.probe.black = key
		end
		self:UpdateMeter()
	elseif tool == "scope1" or tool == "scope2" then
		local ch = tool == "scope1" and 1 or 2
		self.scopeCh[ch] = key
		local pts = {}
		for i = 1, 2 do
			if self.scopeCh[i] ~= "" then pts[i] = self.scopeCh[i] end
		end
		self.session.runner:SetProbes({ self.scopeCh[1] ~= "" and self.scopeCh[1] or "PSU:-", self.scopeCh[2] ~= "" and self.scopeCh[2] or "PSU:-" })
		self:SetTool("select")
	elseif tool == "delete" then
		local occ = Model.Occupancy(circuit)
		local o = occ[key]
		if o and o.kind == "pin" then
			self.session.op({ k = "remove", id = o.id })
		elseif o and o.kind == "wire" then
			self.session.op({ k = "unwire", id = o.id })
		else
			for _, w in pairs(circuit.wires) do
				if w.a == key or w.b == key then
					self.session.op({ k = "unwire", id = w.id })
					break
				end
			end
		end
	else
		local occ = Model.Occupancy(circuit)
		local o = occ[key]
		if o and o.kind == "pin" then
			self:Select(o.id)
		else
			self:Select(nil)
		end
	end
end

function Editor:Select(id)
	self.selected = id
	for _, c in ipairs(self.inspBody:GetChildren()) do
		if c:IsA("GuiObject") and c ~= self.tipLabel then c:Destroy() end
	end
	local comp = id and self.session.circuit.comps[id]
	if not comp then
		self:Redraw()
		return
	end
	local def = Registry.Get(comp.type)
	Kit.Label({ Text = def.name .. "  " .. Registry.Summary(def, comp.props), Font = T.FontBold, TextSize = 13, Parent = self.inspBody, Order = 1 })
	self.inspState = Kit.Label({
		Text = "",
		TextSize = 12,
		Font = T.Mono,
		Color = T.Subtext,
		Wrap = true,
		AutoY = true,
		Size = UDim2.fromScale(1, 0),
		Parent = self.inspBody,
		Order = 2,
	})
	local row = New(
		"Frame",
		{ Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1, LayoutOrder = 3, Parent = self.inspBody },
		{ Kit.List(Enum.FillDirection.Horizontal, 4) }
	)
	if def.interactive == "momentary" then
		local b = Kit.Button({ Text = "Hold to press", Size = UDim2.fromOffset(110, 28), Style = "cyan", Parent = row, TextSize = 12 })
		Kit.Hold(b, function()
			self.session.op({ k = "prop", id = id, key = "pressed", value = true })
		end, function()
			self.session.op({ k = "prop", id = id, key = "pressed", value = false })
		end)
	elseif def.interactive == "toggle" then
		Kit.Button({
			Text = "Flip switch",
			Size = UDim2.fromOffset(100, 28),
			Style = "cyan",
			Parent = row,
			TextSize = 12,
			OnClick = function()
				self.session.op({ k = "prop", id = id, key = "position", value = comp.props.position >= 0.5 and 0 or 1 })
			end,
		})
	end
	-- value editing: option lists cycle, continuous values step
	local opts = def.propOptions and (def.propOptions.resistance or def.propOptions.capacitance or def.propOptions.rating)
	if opts then
		local key = def.propOptions.resistance and "resistance" or (def.propOptions.capacitance and "capacitance" or "rating")
		Kit.Button({
			Text = "−",
			Size = UDim2.fromOffset(30, 28),
			Style = "ghost",
			Parent = row,
			OnClick = function()
				local i = table.find(opts, comp.props[key]) or 1
				self.session.op({ k = "prop", id = id, key = key, value = opts[math.max(1, i - 1)] })
			end,
		})
		Kit.Button({
			Text = "+",
			Size = UDim2.fromOffset(30, 28),
			Style = "ghost",
			Parent = row,
			OnClick = function()
				local i = table.find(opts, comp.props[key]) or 1
				self.session.op({ k = "prop", id = id, key = key, value = opts[math.min(#opts, i + 1)] })
			end,
		})
	end
	for _, envKey in ipairs({ "position", "light", "temperature", "distance" }) do
		if def.props[envKey] ~= nil and def.interactive ~= "toggle" then
			local ranges = { position = { 0, 1, 0.1 }, light = { 0, 1, 0.1 }, temperature = { -10, 80, 5 }, distance = { 5, 200, 5 } }
			local r = ranges[envKey]
			Kit.Button({
				Text = envKey .. " −",
				Size = UDim2.fromOffset(84, 28),
				Style = "ghost",
				Parent = row,
				TextSize = 11,
				OnClick = function()
					self.session.op({ k = "prop", id = id, key = envKey, value = math.clamp(comp.props[envKey] - r[3], r[1], r[2]) })
				end,
			})
			Kit.Button({
				Text = "+",
				Size = UDim2.fromOffset(30, 28),
				Style = "ghost",
				Parent = row,
				OnClick = function()
					self.session.op({ k = "prop", id = id, key = envKey, value = math.clamp(comp.props[envKey] + r[3], r[1], r[2]) })
				end,
			})
		end
	end
	for _, flag in ipairs({ "motion", "magnet" }) do
		if def.props[flag] ~= nil then
			Kit.Button({
				Text = "Toggle " .. flag,
				Size = UDim2.fromOffset(110, 28),
				Style = "cyan",
				Parent = row,
				TextSize = 12,
				OnClick = function()
					self.session.op({ k = "prop", id = id, key = flag, value = not comp.props[flag] })
				end,
			})
		end
	end
	Kit.Button({
		Text = "Remove",
		Size = UDim2.fromOffset(70, 28),
		Style = "danger",
		Parent = row,
		TextSize = 12,
		OnClick = function()
			self:DeleteSelected()
		end,
	})
	self:ShowTip(nil)
	self.tipLabel.Text = def.desc or ""
	self:Redraw()
end

----------------------------------------------------------------- drawing
local function line(parent, a: Vector2, b: Vector2, color: Color3, thickness: number, z: number)
	local d = b - a
	local len = d.Magnitude
	local f = New("Frame", {
		Size = UDim2.fromOffset(len, thickness),
		Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Rotation = math.deg(math.atan2(d.Y, d.X)),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = z,
		Parent = parent,
	}, { Kit.Corner(thickness) })
	return f
end

function Editor:Redraw()
	local circuit = self.session.circuit
	for _, c in ipairs(self.compLayer:GetChildren()) do
		c:Destroy()
	end
	for _, c in ipairs(self.wireLayer:GetChildren()) do
		c:Destroy()
	end
	self:BuildTerminals()
	self.compFrames = {}
	for id, comp in pairs(circuit.comps) do
		local def = Registry.Get(comp.type)
		if not def.offboard then
			local pins = Model.PinPoints(comp)
			local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
			for _, pp in ipairs(pins) do
				local p = holePos(pp.x, pp.y)
				minX, minY = math.min(minX, p.X), math.min(minY, p.Y)
				maxX, maxY = math.max(maxX, p.X), math.max(maxY, p.Y)
				New("Frame", {
					Size = UDim2.fromOffset(7, 7),
					Position = UDim2.fromOffset(p.X - 3.5, p.Y - 3.5),
					BackgroundColor3 = Color3.fromRGB(180, 180, 190),
					ZIndex = 3,
					Parent = self.compLayer,
				}, { Kit.Corner(4) })
			end
			local pad = 6
			local body = New("TextButton", {
				Name = id,
				Size = UDim2.fromOffset(maxX - minX + pad * 2, math.max(maxY - minY, 0) + pad * 2),
				Position = UDim2.fromOffset(minX - pad, minY - pad),
				BackgroundColor3 = def.color,
				BackgroundTransparency = 0.15,
				Text = "",
				AutoButtonColor = false,
				ZIndex = 3,
				Parent = self.compLayer,
			}, { Kit.Corner(5) })
			local label = def.category == "ic" and (string.match(def.name, "^(%S+)")) or Registry.Summary(def, comp.props)
			if label == "" then label = string.match(def.name, "^(%S+)") or "" end
			Kit.Label({
				Text = label,
				TextSize = 10,
				Font = T.FontBold,
				AlignX = Enum.TextXAlignment.Center,
				Size = UDim2.fromScale(1, 1),
				ZIndex = 4,
				Parent = body,
				Color = (def.color.R + def.color.G + def.color.B) > 1.8 and Color3.fromRGB(30, 30, 30) or Color3.new(1, 1, 1),
			})
			if self.selected == id then Kit.Stroke(T.Accent, 2).Parent = body end
			body.Activated:Connect(function()
				if self.tool == "delete" then
					self.session.op({ k = "remove", id = id })
				else
					self:Select(id)
				end
			end)
			body.MouseEnter:Connect(function()
				self:ShowTip(def.name, def.desc)
			end)
			self.compFrames[id] = { body = body, def = def }
			-- polarity marker
			if def.sim == "led" or def.sim == "diode" or def.sim == "zener" or (def.sim == "capacitor" and comp.props.polarized) then
				local k = def.sim == "capacitor" and pins[2] or pins[2]
				local kp = holePos(k.x, k.y)
				New("Frame", {
					Size = UDim2.fromOffset(3, 12),
					Position = UDim2.fromOffset(kp.X - 6 - (minX - pad), minY - pad),
					BackgroundColor3 = Color3.fromRGB(240, 240, 240),
					ZIndex = 4,
					Parent = body,
				})
			end
		end
	end
	for _, w in pairs(circuit.wires) do
		local a, b = self:PointScreenPos(w.a), self:PointScreenPos(w.b)
		if a and b then
			local col = Config.WireColors[w.color].color
			local l = line(self.wireLayer, a, b, col, 4, 5)
			New(
				"Frame",
				{ Size = UDim2.fromOffset(8, 8), Position = UDim2.fromOffset(a.X - 4, a.Y - 4), BackgroundColor3 = col, ZIndex = 5, Parent = self.wireLayer },
				{ Kit.Corner(4) }
			)
			New(
				"Frame",
				{ Size = UDim2.fromOffset(8, 8), Position = UDim2.fromOffset(b.X - 4, b.Y - 4), BackgroundColor3 = col, ZIndex = 5, Parent = self.wireLayer },
				{ Kit.Corner(4) }
			)
			l.BackgroundTransparency = 0.05
		end
	end
	self:RefreshToolbar()
	if self.rebuildCatalog then self.rebuildCatalog() end
end

----------------------------------------------------------------- live updates (called ~10 Hz)
function Editor:UpdateMeter()
	local r = self.session.runner
	local p = self.probe
	local text = "-- . --"
	if p.red and p.black then
		if p.mode == "V" then
			local va, vb = r.solver:VoltageAt(p.red) or 0, r.solver:VoltageAt(p.black) or 0
			text = string.format("%.3f V", va - vb)
		elseif p.mode == "R" or p.mode == "C" then
			local ohms = r.solver:MeasureResistance(p.red, p.black)
			if p.mode == "C" then
				text = (ohms and ohms < 50) and "•))) BEEP" or "OPEN"
			else
				text = (ohms == math.huge or not ohms) and "O.L. Ω" or Registry.FormatValue(ohms, "Ω")
			end
			self.meterHint.Text = "Ω/continuity: like a real meter, measure with power off"
		elseif p.mode == "A" then
			text = "pick a part"
		end
	elseif p.mode == "A" and self.selected then
		local st = r.solver:State(self.selected)
		text = st and Registry.FormatValue(st.i or 0, "A") or "--"
	end
	self.meterText.Text = text
	if p.red and not p.black then
		self.meterHint.Text = "Red on " .. Model.DescribePoint(p.red, self.session.circuit) .. " · now click the black point"
	elseif p.red and p.black then
		self.meterHint.Text = "+" .. Model.DescribePoint(p.red, self.session.circuit) .. "  −" .. Model.DescribePoint(p.black, self.session.circuit)
	end
end

function Editor:Live()
	local r = self.session.runner
	local circuit = self.session.circuit
	-- component glow / state
	for id, f in pairs(self.compFrames or {}) do
		local st = r.solver:State(id)
		local def = f.def
		if st then
			if def.sim == "led" then
				local lvl = st.failed and 0 or math.clamp(st.level or 0, 0, 1)
				f.body.BackgroundTransparency = 0.6 - lvl * 0.6
				f.body.BackgroundColor3 = st.failed and Color3.fromRGB(50, 40, 40) or def.color
			elseif def.sim == "rgbled" and st.levels then
				f.body.BackgroundColor3 = Color3.new(math.min(st.levels.R, 1), math.min(st.levels.G, 1), math.min(st.levels.B, 1))
					:Lerp(Color3.fromRGB(60, 60, 60), 0.15)
			elseif st.failed then
				f.body.BackgroundColor3 = Color3.fromRGB(60, 40, 40)
			end
		end
	end
	if self.selected and self.inspState then
		local st = r.solver:State(self.selected)
		if st then
			local s = string.format("V %.3f V\nI %s\nP %s", st.v or 0, Registry.FormatValue(st.i or 0, "A"), Registry.FormatValue(st.p or 0, "W"))
			if st.mode then
				s ..= "\nmode " .. st.mode
			end
			if st.failed then
				s ..= "\n⚠ " .. st.failed
			end
			self.inspState.Text = s
		end
	end
	-- PSU / generator readouts
	local psu = r.solver:State("PSU")
	if psu then
		self.psuReadout.Text = string.format("%.2f V   %.3f A   %s", psu.v, psu.i, psu.on and string.upper(psu.mode) or "OFF")
		self.psuReadout.TextColor3 = psu.mode == "cc" and T.Warn or T.Good
	end
	self.psuToggle.Text = circuit.bench.psuOn and "OUTPUT ON" or "OUTPUT OFF"
	self.psuToggle.BackgroundColor3 = circuit.bench.psuOn and Color3.fromRGB(5, 150, 105) or T.Panel2
	self.genToggle.Text = circuit.bench.genOn and ("ON · " .. circuit.bench.genWave .. " " .. circuit.bench.genFreq .. " Hz") or "OFF"
	if self.probe.mode == "V" or self.probe.mode == "A" then self:UpdateMeter() end
	-- scope
	local samples = r.scope.samples
	local w, h = self.scopeScreen.AbsoluteSize.X, self.scopeScreen.AbsoluteSize.Y
	local n = #samples
	for ch = 1, 2 do
		local lines = self.scopeLines[ch]
		local active = self.scopeCh[ch] ~= ""
		for i = 1, 80 do
			local idx = n - (80 - i) * 4
			local s = samples[idx]
			local seg = lines[i]
			if active and s then
				local v = s[ch] or 0
				local y = h / 2 - (v / self.scopeScale) * (h / 5) - (ch == 2 and 0 or 0)
				seg.Visible = true
				seg.Position = UDim2.fromOffset((i - 1) * (w / 80), math.clamp(y, 0, h - 2))
				seg.Size = UDim2.fromOffset(math.ceil(w / 80) + 1, 2)
			else
				seg.Visible = false
			end
		end
	end
	local function chText(i)
		local key = self.scopeCh[i]
		if key == "" then return "CH" .. i .. " —" end
		local v = r.solver:VoltageAt(key) or 0
		return string.format("CH%d %s %.2fV", i, Model.DescribePoint(key, circuit), v)
	end
	self.scopeInfo.Text = chText(1) .. "  " .. chText(2) .. string.format("  %.1fV/div", self.scopeScale)
	-- diagnostics (refresh slowly)
	self.diagTick = (self.diagTick or 0) + 1
	if self.diagTick % 5 == 0 then
		for _, c in ipairs(self.diagList:GetChildren()) do
			if c:IsA("GuiObject") then c:Destroy() end
		end
		local diags = r.solver:Diagnostics()
		if #diags == 0 then Kit.Label({ Text = "✓ No problems detected", TextSize = 12, Color = T.Good, Parent = self.diagList }) end
		for i, d in ipairs(diags) do
			if i > 12 then break end
			local col = d.level == "bad" and T.Bad or (d.level == "warn" and T.Warn or T.Subtext)
			Kit.Label({
				Text = (d.level == "bad" and "✖ " or (d.level == "warn" and "⚠ " or "ℹ ")) .. d.text,
				TextSize = 11,
				Color = col,
				Wrap = true,
				AutoY = true,
				Size = UDim2.new(1, -6, 0, 0),
				Order = i,
				Parent = self.diagList,
			})
		end
	end
end

function Editor:Destroy()
	if self.inputConn then self.inputConn:Disconnect() end
	if self.platformConn then self.platformConn:Disconnect() end
	for _, n in ipairs(self.casNames or {}) do
		ContextActionService:UnbindAction(n)
	end
	self.root:Destroy()
end

return Editor
