-- CircuitVerse PcbEditor: schematic nets → footprint placement → two-layer routing → DRC →
-- simulated manufacturing. The design is validated and stored by the server (BenchService).
local UserInputService = game:GetService("UserInputService")
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Pcb = require(OW.Simulation.PcbModel)
local Kit = require(script.Parent.Kit)
local State = require(script.Parent.Parent.Controllers.State)
local T = Kit.Theme
local New = Kit.New

local PE = {}
PE.__index = PE
local CELL = 22

local NET_COLORS = {
	Color3.fromRGB(248, 113, 113),
	Color3.fromRGB(96, 165, 250),
	Color3.fromRGB(74, 222, 128),
	Color3.fromRGB(250, 204, 21),
	Color3.fromRGB(192, 132, 252),
	Color3.fromRGB(45, 212, 191),
	Color3.fromRGB(251, 146, 60),
	Color3.fromRGB(244, 114, 182),
}

function PE.new(parent, s, screen)
	local self = setmetatable({}, PE)
	self.s, self.screen = s, screen
	self.mode = "place"
	self.layer = "T"
	self.rot = 0
	self.root = New("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = parent })
	local side = Kit.Panel({ Size = UDim2.new(0, 250, 1, 0), Position = UDim2.new(), AnchorPoint = Vector2.new(), Parent = self.root, Color = T.Bg })
	self.side = Kit.Scroll({ Size = UDim2.new(1, -8, 1, -8), Position = UDim2.fromOffset(4, 4), Parent = side, Gap = 5 })
	Kit.Pad(6).Parent = self.side
	local bar = New(
		"Frame",
		{ Size = UDim2.new(1, -260, 0, 36), Position = UDim2.fromOffset(258, 0), BackgroundTransparency = 1, Parent = self.root },
		{ Kit.List(Enum.FillDirection.Horizontal, 5) }
	)
	self.modeButtons = {}
	for i, m in ipairs({ { "place", "Place" }, { "route", "Route" }, { "via", "Via" }, { "erase", "Erase" } }) do
		self.modeButtons[m[1]] = Kit.Button({
			Text = m[2],
			Size = UDim2.fromOffset(70, 32),
			Style = "ghost",
			Order = i,
			Parent = bar,
			TextSize = 13,
			OnClick = function()
				self.mode = m[1]
				self.routeStart = nil
				self:Refresh()
			end,
		})
	end
	self.layerBtn = Kit.Button({
		Text = "Layer: TOP",
		Size = UDim2.fromOffset(110, 32),
		Style = "ghost",
		Order = 5,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			if self.design.layers < 2 then
				self.design.layers = 2
				State.Toast("info", "Two-layer board", "Bottom copper enabled (raises the manufacturing cost).")
			end
			self.layer = self.layer == "T" and "B" or "T"
			self:Refresh()
			self:Push()
		end,
	})
	Kit.Button({
		Name = "RotateButton",
		Text = "⟳ Rotate",
		Size = UDim2.fromOffset(84, 32),
		Style = "ghost",
		Order = 5,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			self:Rotate()
		end,
	})
	Kit.Button({
		Text = "Run DRC",
		Size = UDim2.fromOffset(90, 32),
		Style = "cyan",
		Order = 6,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			self:Push(true)
		end,
	})
	Kit.Button({
		Text = "Manufacture",
		Size = UDim2.fromOffset(110, 32),
		Style = "primary",
		Order = 7,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			self:Manufacture()
		end,
	})
	self.status = Kit.Label({ Text = "", TextSize = 12, Color = T.Subtext, Size = UDim2.fromOffset(420, 32), Order = 8, Parent = bar })
	self.canvasHolder = New("ScrollingFrame", {
		Size = UDim2.new(1, -260, 1, -42),
		Position = UDim2.fromOffset(258, 40),
		BackgroundColor3 = Color3.fromRGB(13, 14, 20),
		ScrollBarThickness = 6,
		BorderSizePixel = 0,
		CanvasSize = UDim2.fromOffset(1000, 800),
		ScrollingDirection = Enum.ScrollingDirection.XY,
		Parent = self.root,
	}, { Kit.Corner(10) })
	self.conn = UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and (input.KeyCode == Enum.KeyCode.R or input.KeyCode == Enum.KeyCode.ButtonY) then self:Rotate() end
	end)
	self:FromServer()
	return self
end

function PE:FromServer()
	if self.pushPending then return end
	local data = self.s.state.pcb
	self.design = data and Pcb.Deserialize(data) or nil
	if self.design and data then self.design.manufactured = data.m == true end
	self.result = self.s.state.pcbResult
	self:Refresh()
end

function PE:Push(now)
	if not self.design then return end
	local function send()
		self.pushPending = false
		self.s.op({ k = "pcb", data = Pcb.Serialize(self.design) }, true)
	end
	if now then
		send()
		self:ShowDrc()
		return
	end
	if not self.pushPending then
		self.pushPending = true
		task.delay(0.8, send)
	end
end

function PE:Manufacture()
	if not self.design then return end
	local a = Pcb.Analyze(self.design)
	if a.drcErrors > 0 or a.unrouted > 0 then
		State.Toast("warn", "Not ready for fabrication", a.drcErrors .. " DRC error(s), " .. a.unrouted .. " unrouted")
		self:ShowDrc()
		return
	end
	self.s.op({ k = "pcb", data = Pcb.Serialize(self.design) }, true)
	Kit.Confirm(
		self.screen,
		"Send to fabrication?",
		"FR-4, "
			.. self.design.layers
			.. " layer(s), "
			.. self.design.w / 10
			.. "×"
			.. self.design.h / 10
			.. " in. Cost is shown after quoting. The board goes into your inventory for assembly at a soldering station.",
		function()
			local ok, res = self.s.op({ k = "pcbManufacture", material = "fr4" })
			if ok and res then
				State.Toast("good", "PCB manufactured", string.format("Cost ◆%.1f · yield %d%% · %d holes. %s", res.cost, res.yield, res.holes, res.note))
			end
		end,
		"Fabricate"
	)
end

function PE:ShowDrc()
	if not self.design then return end
	local a = Pcb.Analyze(self.design)
	self.lastAnalysis = a
	self:Refresh()
end

function PE:Refresh()
	for _, c in ipairs(self.side:GetChildren()) do
		if c:IsA("GuiObject") then c:Destroy() end
	end
	for _, c in ipairs(self.canvasHolder:GetChildren()) do
		if c:IsA("GuiObject") then c:Destroy() end
	end
	for m, b in pairs(self.modeButtons) do
		b.BackgroundColor3 = self.mode == m and T.Accent or T.Panel2
	end
	self.layerBtn.Text = "Layer: " .. (self.layer == "T" and "TOP" or "BOTTOM")
	local order = 0
	local function side(text, color, size)
		order += 1
		return Kit.Label({
			Text = text,
			TextSize = size or 12,
			Color = color or T.Text,
			Wrap = true,
			AutoY = true,
			Size = UDim2.new(1, -6, 0, 0),
			Order = order,
			Parent = self.side,
			Rich = true,
		})
	end
	if not self.design then
		side("<b>NEW PCB PROJECT</b>", T.Accent2)
		for id, tpl in pairs(Pcb.Templates) do
			order += 1
			Kit.Button({
				Text = tpl.name,
				Size = UDim2.new(1, -6, 0, 32),
				Style = "ghost",
				Order = order,
				Parent = self.side,
				TextSize = 12,
				OnClick = function()
					self.s.op({ k = "pcbNew", template = id })
				end,
			})
		end
		side("Each template comes with its schematic netlist. Place the footprints, route every net, pass DRC, then manufacture.", T.Subtext)
		return
	end
	local d = self.design
	local a = Pcb.Analyze(d)
	side(
		"<b>"
			.. ((d.template and Pcb.Templates[d.template].name) or "Custom board")
			.. "</b>  "
			.. d.w / 10
			.. "×"
			.. d.h / 10
			.. " in · "
			.. d.layers
			.. " layer(s)",
		T.Accent2,
		13
	)
	side(
		string.format(
			"DRC: <font color='%s'>%d error(s)</font> · unrouted: <font color='%s'>%d</font> · %s",
			a.drcErrors > 0 and "#F87171" or "#34D399",
			a.drcErrors,
			a.unrouted > 0 and "#FBBF24" or "#34D399",
			a.unrouted,
			d.manufactured and "<font color='#34D399'>MANUFACTURED</font>" or "not manufactured"
		)
	)
	side("<b>PARTS</b> (click, then click the board · R rotates)", T.Subtext)
	local refs = {}
	for ref in pairs(d.parts) do
		table.insert(refs, ref)
	end
	table.sort(refs)
	for _, ref in ipairs(refs) do
		local p = d.parts[ref]
		order += 1
		Kit.Button({
			Text = (p.placed and "✓ " or "○ ") .. ref .. "  " .. p.value .. "  [" .. p.fp .. "]",
			Size = UDim2.new(1, -6, 0, 26),
			Style = self.placing == ref and "primary" or "ghost",
			Order = order,
			Parent = self.side,
			TextSize = 12,
			OnClick = function()
				self.placing = ref
				self.mode = "place"
				self:Refresh()
			end,
		})
	end
	side("<b>NETS</b>", T.Subtext)
	local netNames = {}
	for name in pairs(d.nets) do
		table.insert(netNames, name)
	end
	table.sort(netNames)
	self.netColor = {}
	for i, name in ipairs(netNames) do
		local c = NET_COLORS[(i - 1) % #NET_COLORS + 1]
		self.netColor[name] = c
		side(string.format("<font color='#%02X%02X%02X'>■</font> %s: %s", c.R * 255, c.G * 255, c.B * 255, name, table.concat(d.nets[name], ", ")))
	end
	if #a.errors > 0 or #a.unroutedList > 0 then
		side("<b>CHECKS</b>", T.Subtext)
		for _, e in ipairs(a.errors) do
			side("✖ " .. e.text, T.Bad)
		end
		for _, u in ipairs(a.unroutedList) do
			side("○ " .. u, T.Warn)
		end
	end
	order += 1
	Kit.Button({
		Text = "New project",
		Size = UDim2.new(1, -6, 0, 28),
		Style = "danger",
		Order = 200,
		Parent = self.side,
		TextSize = 12,
		OnClick = function()
			Kit.Confirm(self.screen, "Start a new PCB?", "The current layout on this bench will be replaced.", function()
				self.design = nil
				self.s.state.pcb = nil
				self:Refresh()
			end)
		end,
	})
	self:DrawBoard(a)
end

function PE:DrawBoard(a)
	local d = self.design
	local holder = self.canvasHolder
	local board = New(
		"Frame",
		{ Size = UDim2.fromOffset(d.w * CELL, d.h * CELL), Position = UDim2.fromOffset(20, 20), BackgroundColor3 = Color3.fromRGB(16, 80, 44), Parent = holder },
		{ Kit.Corner(6), Kit.Stroke(Color3.fromRGB(220, 220, 200), 2) }
	)
	-- cells (click targets)
	for x = 0, d.w - 1 do
		for y = 0, d.h - 1 do
			local c = New("TextButton", {
				Size = UDim2.fromOffset(CELL, CELL),
				Position = UDim2.fromOffset(x * CELL, y * CELL),
				BackgroundTransparency = 1,
				Text = "",
				ZIndex = 2,
				Parent = board,
			})
			c.Activated:Connect(function()
				self:CellClicked(x, y)
			end)
		end
	end
	-- part area below the board for unplaced parts
	Kit.Label({
		Text = "Unplaced parts wait below the board outline",
		TextSize = 11,
		Color = T.Subtext,
		Size = UDim2.fromOffset(300, 16),
		Position = UDim2.fromOffset(20, d.h * CELL + 28),
		Parent = holder,
	})
	local function center(x, y)
		return Vector2.new(x * CELL + CELL / 2, y * CELL + CELL / 2)
	end
	-- traces
	for _, seg in ipairs(d.segs) do
		local pa, pb = center(seg[2], seg[3]), center(seg[4], seg[5])
		local dv = pb - pa
		New("Frame", {
			Size = UDim2.fromOffset(dv.Magnitude + 8, 7),
			Position = UDim2.fromOffset((pa.X + pb.X) / 2, (pa.Y + pb.Y) / 2),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Rotation = math.deg(math.atan2(dv.Y, dv.X)),
			BackgroundColor3 = seg[1] == "T" and Color3.fromRGB(214, 160, 70) or Color3.fromRGB(80, 130, 220),
			BackgroundTransparency = seg[1] == self.layer and 0 or 0.45,
			BorderSizePixel = 0,
			ZIndex = seg[1] == "T" and 4 or 3,
			Parent = board,
		}, { Kit.Corner(3) })
	end
	for _, v in ipairs(d.vias) do
		local p = center(v[1], v[2])
		New("Frame", {
			Size = UDim2.fromOffset(10, 10),
			Position = UDim2.fromOffset(p.X - 5, p.Y - 5),
			BackgroundColor3 = Color3.fromRGB(200, 200, 210),
			ZIndex = 5,
			Parent = board,
		}, { Kit.Corner(5) })
	end
	-- pads + silkscreen + ratsnest
	local padPos = {}
	for ref, p in pairs(d.parts) do
		if p.placed then
			local pads = Pcb.PadPositions(p)
			local minX, minY = math.huge, math.huge
			for i, pos in ipairs(pads) do
				local c = center(pos.x, pos.y)
				padPos[ref .. "." .. i] = c
				local net
				for name, pins in pairs(d.nets) do
					if table.find(pins, ref .. "." .. i) then net = name end
				end
				New("Frame", {
					Size = UDim2.fromOffset(14, 14),
					Position = UDim2.fromOffset(c.X - 7, c.Y - 7),
					BackgroundColor3 = Color3.fromRGB(230, 190, 90),
					ZIndex = 6,
					Parent = board,
				}, { Kit.Corner(i == 1 and 2 or 7), Kit.Stroke(net and self.netColor[net] or Color3.new(1, 1, 1), 2) })
				minX, minY = math.min(minX, c.X), math.min(minY, c.Y)
			end
			Kit.Label({
				Text = ref,
				TextSize = 11,
				Font = T.FontBold,
				Color = Color3.fromRGB(240, 240, 230),
				Size = UDim2.fromOffset(40, 12),
				Position = UDim2.fromOffset(minX - 8, minY - 22),
				ZIndex = 6,
				Parent = board,
			})
		end
	end
	for name, pins in pairs(d.nets) do
		local first = nil
		for _, pin in ipairs(pins) do
			local p = padPos[pin]
			if p then
				if first then
					local dv = p - first
					New("Frame", {
						Size = UDim2.fromOffset(dv.Magnitude, 1),
						Position = UDim2.fromOffset((p.X + first.X) / 2, (p.Y + first.Y) / 2),
						AnchorPoint = Vector2.new(0.5, 0.5),
						Rotation = math.deg(math.atan2(dv.Y, dv.X)),
						BackgroundColor3 = self.netColor[name] or Color3.new(1, 1, 1),
						BackgroundTransparency = 0.5,
						BorderSizePixel = 0,
						ZIndex = 7,
						Parent = board,
					})
				end
				first = first or p
			end
		end
	end
	-- DRC markers
	for _, e in ipairs(a.errors) do
		if e.x then
			local c = center(e.x, e.y)
			New("Frame", {
				Size = UDim2.fromOffset(CELL, CELL),
				Position = UDim2.fromOffset(c.X - CELL / 2, c.Y - CELL / 2),
				BackgroundColor3 = T.Bad,
				BackgroundTransparency = 0.5,
				ZIndex = 8,
				Parent = board,
			}, { Kit.Corner(4) })
		end
	end
	if self.routeStart then
		local c = center(self.routeStart.x, self.routeStart.y)
		New(
			"Frame",
			{ Size = UDim2.fromOffset(12, 12), Position = UDim2.fromOffset(c.X - 6, c.Y - 6), BackgroundColor3 = T.Accent2, ZIndex = 9, Parent = board },
			{ Kit.Corner(6) }
		)
	end
	local hints = {
		place = "Pick a part on the left, then click its pin-1 position",
		route = "Click the start cell, then the end cell (L-shaped routes are split automatically)",
		via = "Click to drop a via between layers",
		erase = "Click copper on the current layer to remove it",
	}
	self.status.Text = hints[self.mode]
end

function PE:CellClicked(x, y)
	local d = self.design
	if self.mode == "place" then
		if not self.placing then
			self.status.Text = "Choose a part from the list first"
			return
		end
		local _, warn = Pcb.PlacePart(d, self.placing, x, y, self.rot)
		if warn then self.status.Text = warn end
		self.placing = nil
	elseif self.mode == "route" then
		if not self.routeStart then
			self.routeStart = { x = x, y = y }
		else
			local s0 = self.routeStart
			self.routeStart = nil
			local dx, dy = x - s0.x, y - s0.y
			local ok, err
			if dx == 0 or dy == 0 or math.abs(dx) == math.abs(dy) then
				ok, err = Pcb.AddTrace(d, self.layer, s0.x, s0.y, x, y)
			else
				ok, err = Pcb.AddTrace(d, self.layer, s0.x, s0.y, x, s0.y)
				if ok then
					ok, err = Pcb.AddTrace(d, self.layer, x, s0.y, x, y)
				end
			end
			if not ok then State.Toast("warn", "Can't route there", err) end
		end
	elseif self.mode == "via" then
		local ok, err = Pcb.AddVia(d, x, y)
		if not ok then State.Toast("warn", "Can't add via", err) end
	elseif self.mode == "erase" then
		Pcb.RemoveAt(d, x, y, self.layer)
	end
	self:Refresh()
	self:Push()
end

function PE:Rotate()
	self.rot = (self.rot + 1) % 4
	self.status.Text = "Rotation " .. self.rot * 90 .. "°"
end

function PE:Destroy()
	if self.conn then self.conn:Disconnect() end
	self.root:Destroy()
end

return PE
