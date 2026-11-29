-- CircuitVerse LogicEditor: node-based digital logic designer. The graph compiles to VeriLite and is
-- simulated by the same engine as the FPGA lab; wires light up with their live logic level.
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Graph = require(OW.Simulation.LogicGraph)
local UserInputService = game:GetService("UserInputService")
local Kit = require(script.Parent.Kit)
local State = require(script.Parent.Parent.Controllers.State)
local T = Kit.Theme
local New = Kit.New

local LE = {}
LE.__index = LE

local NODE_W = 120

function LE.new(parent, s, screen)
	local self = setmetatable({}, LE)
	self.s, self.screen = s, screen
	self.graph = Graph.Deserialize(s.state.graph)
	self.inputs = {}
	self.pending = nil
	self.mode = "edit"
	self.root = New("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = parent })
	-- palette
	local pal = Kit.Panel({ Size = UDim2.new(0, 190, 1, 0), Position = UDim2.new(), AnchorPoint = Vector2.new(), Parent = self.root, Color = T.Bg })
	local list = Kit.Scroll({ Size = UDim2.new(1, -8, 1, -8), Position = UDim2.fromOffset(4, 4), Parent = pal, Gap = 3 })
	local cats = {}
	for name, def in pairs(Graph.Types) do
		cats[def.category] = cats[def.category] or {}
		table.insert(cats[def.category], name)
	end
	local order = 0
	for _, cat in ipairs({ "I/O", "Gates", "Blocks", "Arithmetic", "Sequential", "Memory", "Bus", "CPU" }) do
		if cats[cat] then
			table.sort(cats[cat])
			order += 1
			Kit.Label({ Text = string.upper(cat), TextSize = 11, Font = T.FontBold, Color = T.Accent2, Order = order, Parent = list })
			for _, name in ipairs(cats[cat]) do
				order += 1
				Kit.Button({
					Text = name,
					Size = UDim2.new(1, -8, 0, 26),
					Style = "ghost",
					Order = order,
					Parent = list,
					TextSize = 12,
					OnClick = function()
						local pz = self.s.state.puzzle
						if pz and not (pz.parts and pz.parts[name]) then
							State.Toast("info", "Not in this puzzle", "This puzzle is built from its own blocks only.")
							return
						end
						local n = Graph.AddNode(self.graph, name, 40 + math.random(0, 200), 40 + math.random(0, 200))
						if n then self:Changed() end
					end,
				})
			end
		end
	end
	-- toolbar
	local bar = New(
		"Frame",
		{ Size = UDim2.new(1, -200, 0, 36), Position = UDim2.fromOffset(198, 0), BackgroundTransparency = 1, Parent = self.root },
		{ Kit.List(Enum.FillDirection.Horizontal, 5) }
	)
	self.modeBtn = Kit.Button({
		Text = "Mode: Edit",
		Size = UDim2.fromOffset(110, 32),
		Style = "ghost",
		Order = 1,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			self.mode = self.mode == "edit" and "delete" or "edit"
			self.modeBtn.Text = "Mode: " .. (self.mode == "edit" and "Edit" or "Delete")
			self.modeBtn.BackgroundColor3 = self.mode == "delete" and Color3.fromRGB(185, 28, 28) or T.Panel2
		end,
	})
	Kit.Button({
		Text = "Truth table",
		Size = UDim2.fromOffset(100, 32),
		Style = "cyan",
		Order = 2,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			self:ShowTruthTable()
		end,
	})
	Kit.Button({
		Text = "Export HDL",
		Size = UDim2.fromOffset(100, 32),
		Style = "ghost",
		Order = 3,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			local src = Graph.ToHDL(self.graph)
			local w = Kit.Window(screen, "Generated VeriLite", UDim2.fromOffset(640, 480))
			local box = Kit.TextBox({ Text = src, Multi = true, Mono = true, Size = UDim2.fromScale(1, 1), Parent = w.body, TextSize = 12, ZIndex = 13 })
			box.TextEditable = false
		end,
	})
	Kit.Button({
		Text = "Clear",
		Size = UDim2.fromOffset(70, 32),
		Style = "danger",
		Order = 4,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			Kit.Confirm(screen, "Clear the design?", "Remove every block and connection?", function()
				self.graph = Graph.New()
				self:Changed()
			end)
		end,
	})
	self.status = Kit.Label({
		Text = "Click an output port, then an input port to connect. Click INPUT blocks to toggle them.",
		TextSize = 12,
		Color = T.Subtext,
		Size = UDim2.fromOffset(520, 32),
		Order = 5,
		Parent = bar,
	})
	-- canvas
	self.canvas = New("ScrollingFrame", {
		Size = UDim2.new(1, -200, 1, -42),
		Position = UDim2.fromOffset(198, 40),
		BackgroundColor3 = Color3.fromRGB(13, 14, 20),
		CanvasSize = UDim2.fromOffset(2000, 1400),
		ScrollBarThickness = 6,
		BorderSizePixel = 0,
		Parent = self.root,
	}, { Kit.Corner(10) })
	for i = 0, 40 do
		New("Frame", {
			Size = UDim2.new(0, 1, 1, 0),
			Position = UDim2.fromOffset(i * 50, 0),
			BackgroundColor3 = Color3.fromRGB(24, 26, 36),
			BorderSizePixel = 0,
			Parent = self.canvas,
		})
	end
	for i = 0, 28 do
		New("Frame", {
			Size = UDim2.new(1, 0, 0, 1),
			Position = UDim2.fromOffset(0, i * 50),
			BackgroundColor3 = Color3.fromRGB(24, 26, 36),
			BorderSizePixel = 0,
			Parent = self.canvas,
		})
	end
	self.edgeLayer = New("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 2, Parent = self.canvas })
	self.nodeLayer = New("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 3, Parent = self.canvas })
	self:Rebuild()
	self.clock = 0
	self.conn = s.Updated:Connect(function()
		self:Tick()
	end)
	return self
end

function LE:Changed()
	self:Rebuild()
	if not self.syncPending then
		self.syncPending = true
		task.delay(1, function()
			self.syncPending = false
			-- refused (e.g. a puzzle rule): go back to the server's graph
			local data = Graph.Serialize(self.graph)
			if self.s.op({ k = "graph", data = data }, true) then
				-- our own edits are sent quietly (no echo): keep the session's copy current for the puzzle strip
				self.s.state.graph = data
			else
				self:FromServer()
			end
		end)
	end
end
function LE:FromServer()
	if self.syncPending then return end
	self.graph = Graph.Deserialize(self.s.state.graph)
	self:Rebuild()
end

local function portPos(node, def, port, isOut)
	local list = isOut and def.outs or def.ins
	for i, p in ipairs(list) do
		if p[1] == port then return Vector2.new(node.x + (isOut and NODE_W or 0), node.y + 28 + (i - 1) * 20 + 8) end
	end
	return Vector2.new(node.x, node.y)
end

function LE:Rebuild()
	for _, c in ipairs(self.nodeLayer:GetChildren()) do
		c:Destroy()
	end
	self.ports = {}
	self.nodeFrames = {}
	local sim, _, errs, portMap = Graph.Compile(self.graph)
	self.sim, self.portMap = sim, portMap
	if not sim then
		self.status.Text = "⚠ " .. (errs and errs[1] and errs[1].msg or "compile error")
		self.status.TextColor3 = T.Warn
	else
		self.status.TextColor3 = T.Subtext
	end
	for id, n in pairs(self.graph.nodes) do
		local def = Graph.Types[n.type]
		local h = 30 + math.max(#def.ins, #def.outs, 1) * 20
		local color = def.io and T.Accent
			or (
				def.category == "Gates" and Color3.fromRGB(37, 99, 235)
				or (def.category == "CPU" and Color3.fromRGB(190, 24, 93) or Color3.fromRGB(13, 148, 136))
			)
		local f = New("TextButton", {
			Name = id,
			Size = UDim2.fromOffset(NODE_W, h),
			Position = UDim2.fromOffset(n.x, n.y),
			BackgroundColor3 = T.Panel2,
			Text = "",
			AutoButtonColor = false,
			ZIndex = 3,
			Parent = self.nodeLayer,
		}, { Kit.Corner(8), Kit.Stroke(color, 1) })
		local head = New("Frame", { Size = UDim2.new(1, 0, 0, 22), BackgroundColor3 = color, ZIndex = 3, Parent = f }, { Kit.Corner(8) })
		if def.io then
			-- I/O blocks: the name is editable (missions and the generated HDL use it as the port name)
			local nameBox = New("TextBox", {
				Name = "NameBox",
				Text = n.label or id,
				PlaceholderText = "name",
				ClearTextOnFocus = false,
				Font = T.FontBold,
				TextSize = 12,
				TextColor3 = Color3.new(1, 1, 1),
				TextXAlignment = Enum.TextXAlignment.Left,
				BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = 0.75,
				Size = UDim2.new(1, -62, 1, -4),
				Position = UDim2.fromOffset(4, 2),
				ZIndex = 4,
				Parent = head,
			}, { Kit.Corner(4) })
			Kit.Label({
				Text = n.type,
				TextSize = 10,
				Color = Color3.fromRGB(220, 230, 255),
				AlignX = Enum.TextXAlignment.Right,
				Size = UDim2.new(0, 54, 1, 0),
				Position = UDim2.new(1, -58, 0, 0),
				ZIndex = 4,
				Parent = head,
			})
			nameBox.FocusLost:Connect(function()
				if nameBox.Text == (n.label or id) then return end
				local ok, err = Graph.SetLabel(self.graph, id, nameBox.Text)
				if ok then
					self.status.Text = "Renamed to " .. n.label
					self:Changed()
				else
					self.status.Text = "⚠ " .. tostring(err)
					nameBox.Text = n.label or id
				end
			end)
		else
			Kit.Label({
				Text = n.type,
				Font = T.FontBold,
				TextSize = 12,
				Size = UDim2.new(1, -8, 1, 0),
				Position = UDim2.fromOffset(6, 0),
				ZIndex = 4,
				Parent = head,
				Truncate = true,
			})
		end
		self.nodeFrames[id] = f
		for i, p in ipairs(def.ins) do
			local b = New("TextButton", {
				Size = UDim2.fromOffset(12, 12),
				Position = UDim2.fromOffset(-6, 28 + (i - 1) * 20 + 2),
				BackgroundColor3 = Color3.fromRGB(120, 125, 145),
				Text = "",
				ZIndex = 5,
				Parent = f,
			}, { Kit.Corner(6) })
			Kit.Label({
				Text = p[1] .. (p[2] > 1 and ("[" .. p[2] .. "]") or ""),
				TextSize = 11,
				Color = T.Subtext,
				Size = UDim2.fromOffset(60, 14),
				Position = UDim2.fromOffset(10, 28 + (i - 1) * 20 + 1),
				ZIndex = 4,
				Parent = f,
			})
			b.Activated:Connect(function()
				self:PortClicked(id, p[1], false)
			end)
		end
		for i, p in ipairs(def.outs) do
			local b = New("TextButton", {
				Size = UDim2.fromOffset(12, 12),
				Position = UDim2.new(1, -6, 0, 28 + (i - 1) * 20 + 2),
				BackgroundColor3 = T.Accent2,
				Text = "",
				ZIndex = 5,
				Parent = f,
			}, { Kit.Corner(6) })
			Kit.Label({
				Text = p[1],
				TextSize = 11,
				Color = T.Subtext,
				AlignX = Enum.TextXAlignment.Right,
				Size = UDim2.fromOffset(60, 14),
				Position = UDim2.new(1, -70, 0, 28 + (i - 1) * 20 + 1),
				ZIndex = 4,
				Parent = f,
			})
			b.Activated:Connect(function()
				self:PortClicked(id, p[1], true)
			end)
		end
		if def.io == "in" then
			self.inputs[id] = self.inputs[id] or 0
			local v = Kit.Label({
				Name = "Value",
				Text = tostring(self.inputs[id]),
				Font = T.FontBold,
				TextSize = 18,
				AlignX = Enum.TextXAlignment.Center,
				Size = UDim2.fromOffset(40, 30),
				Position = UDim2.fromOffset(40, 24),
				ZIndex = 4,
				Parent = f,
			})
			v.TextColor3 = self.inputs[id] == 1 and T.Good or T.Subtext
		elseif def.io == "out" then
			New("Frame", {
				Name = "Lamp",
				Size = UDim2.fromOffset(18, 18),
				Position = UDim2.fromOffset(60, 26),
				BackgroundColor3 = Color3.fromRGB(60, 60, 70),
				ZIndex = 4,
				Parent = f,
			}, { Kit.Corner(9) })
		end
		-- drag to move / click to toggle or delete
		-- mouse or a finger drags (moves follow the whole screen, so a fast drag doesn't drop the block);
		-- a plain click / tap / gamepad A toggles an input or deletes in delete mode
		local function clicked()
			if self.mode == "delete" then
				Graph.RemoveNode(self.graph, id)
				self:Changed()
			elseif def.io == "in" then
				self.inputs[id] = 1 - (self.inputs[id] or 0)
				self:Rebuild()
			end
		end
		f.InputBegan:Connect(function(input)
			local t = input.UserInputType
			if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then return end
			local start, startPos, moved = input.Position, Vector2.new(n.x, n.y), false
			local scroller = f:FindFirstAncestorWhichIsA("ScrollingFrame")
			if scroller and t == Enum.UserInputType.Touch then scroller.ScrollingEnabled = false end
			local moveConn, endConn
			moveConn = UserInputService.InputChanged:Connect(function(m)
				local follows = (t == Enum.UserInputType.Touch and m == input)
					or (t ~= Enum.UserInputType.Touch and m.UserInputType == Enum.UserInputType.MouseMovement)
				if not follows then return end
				local d = m.Position - start
				if d.Magnitude > 4 then moved = true end
				n.x = math.max(0, math.floor((startPos.X + d.X) / 10) * 10)
				n.y = math.max(0, math.floor((startPos.Y + d.Y) / 10) * 10)
				f.Position = UDim2.fromOffset(n.x, n.y)
				self:DrawEdges()
			end)
			endConn = UserInputService.InputEnded:Connect(function(e)
				if not (e == input or (t ~= Enum.UserInputType.Touch and e.UserInputType == t)) then return end
				moveConn:Disconnect()
				endConn:Disconnect()
				if scroller then scroller.ScrollingEnabled = true end
				if moved then
					self:Changed()
				else
					clicked()
				end
			end)
		end)
		f.Activated:Connect(function(input)
			if input and input.KeyCode == Enum.KeyCode.ButtonA then clicked() end
		end)
	end
	self:DrawEdges()
end

function LE:PortClicked(id, port, isOut)
	if isOut then
		self.pending = { id = id, port = port }
		self.status.Text = "Now click an input port to connect " .. port
		return
	end
	if self.mode == "delete" then
		for k, e in pairs(self.graph.edges) do
			if e.to == id and e.toPort == port then self.graph.edges[k] = nil end
		end
		self:Changed()
		return
	end
	if not self.pending then
		self.status.Text = "Click an OUTPUT port first (right side of a block)"
		return
	end
	local e, err = Graph.Connect(self.graph, self.pending.id, self.pending.port, id, port)
	self.pending = nil
	if not e then
		self.status.Text = "⚠ " .. err
		return
	end
	self.status.Text = "Connected. Click an output port to start the next wire."
	self:Changed()
end

function LE:DrawEdges()
	for _, c in ipairs(self.edgeLayer:GetChildren()) do
		c:Destroy()
	end
	self.edgeFrames = {}
	for key, e in pairs(self.graph.edges) do
		local a, b = self.graph.nodes[e.from], self.graph.nodes[e.to]
		if a and b then
			local pa = portPos(a, Graph.Types[a.type], e.fromPort, true)
			local pb = portPos(b, Graph.Types[b.type], e.toPort, false)
			local d = pb - pa
			local f = New("Frame", {
				Size = UDim2.fromOffset(d.Magnitude, 3),
				Position = UDim2.fromOffset((pa.X + pb.X) / 2, (pa.Y + pb.Y) / 2),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Rotation = math.deg(math.atan2(d.Y, d.X)),
				BackgroundColor3 = Color3.fromRGB(90, 96, 120),
				BorderSizePixel = 0,
				ZIndex = 2,
				Parent = self.edgeLayer,
			})
			self.edgeFrames[key] = { f = f, sig = e.from .. "_" .. e.fromPort }
		end
	end
end

function LE:Tick()
	local sim = self.sim
	if not sim then return end
	self.clock += 1
	for id, n in pairs(self.graph.nodes) do
		local def = Graph.Types[n.type]
		if def.io == "in" then sim:Set(self.portMap[id], self.inputs[id] or 0) end
	end
	local ok
	local clocks = {}
	for id, n in pairs(self.graph.nodes) do
		if Graph.Types[n.type].io == "clock" then table.insert(clocks, { name = self.portMap[id], period = n.period or 2 }) end
	end
	if #clocks > 0 and self.clock % 10 == 0 then
		ok = sim:Clock(clocks[1].name, 1)
	else
		ok = sim:Advance(1)
	end
	if not ok then
		self.status.Text = "⚠ " .. tostring(sim.error and sim.error.msg)
		return
	end
	for id, n in pairs(self.graph.nodes) do
		local def = Graph.Types[n.type]
		local f = self.nodeFrames[id]
		if def.io == "out" and f then
			local lamp = f:FindFirstChild("Lamp")
			if lamp then lamp.BackgroundColor3 = sim:Get(self.portMap[id]) ~= 0 and Color3.fromRGB(74, 222, 128) or Color3.fromRGB(60, 60, 70) end
		end
	end
	for _, e in pairs(self.edgeFrames or {}) do
		local v = sim:Get(e.sig)
		e.f.BackgroundColor3 = v ~= 0 and T.Accent2 or Color3.fromRGB(90, 96, 120)
	end
end

function LE:ShowTruthTable()
	local tt, errs = Graph.TruthTable(self.graph)
	local w = Kit.Window(self.screen, "Truth table", UDim2.fromOffset(520, 460))
	if not tt then
		Kit.Label({ Text = errs[1].msg, Wrap = true, Size = UDim2.new(1, 0, 0, 60), Color = T.Warn, Parent = w.body, ZIndex = 13 })
		return
	end
	local sc = Kit.Scroll({ Parent = w.body, Gap = 2, ZIndex = 13 })
	local head = table.concat(tt.inputs, "  ") .. "  │  " .. table.concat(tt.outputs, "  ")
	Kit.Label({ Text = head, Font = T.Mono, TextSize = 14, Color = T.Accent2, Parent = sc, Order = 0, ZIndex = 13 })
	for i, row in ipairs(tt.rows) do
		local ins, outs = {}, {}
		for j, v in ipairs(row.ins) do
			ins[j] = string.rep(" ", #tt.inputs[j] - 1) .. v
		end
		for j, v in ipairs(row.outs) do
			outs[j] = string.rep(" ", #tt.outputs[j] - 1) .. v
		end
		Kit.Label({ Text = table.concat(ins, "  ") .. "  │  " .. table.concat(outs, "  "), Font = T.Mono, TextSize = 14, Parent = sc, Order = i, ZIndex = 13 })
	end
end

function LE:Destroy()
	if self.conn then self.conn:Disconnect() end
	self.root:Destroy()
end

return LE
