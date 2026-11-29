-- CircuitVerse BlocksEditor: build an Uno program from blocks instead of typing CLite.
-- Blocks become real CLite (Languages/Blocks) that is uploaded and checked exactly like typed code; the Code tab
-- shows what the blocks wrote. Works with mouse, touch and gamepad: every block, field and action is a button or
-- a text box.
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Blocks = require(OW.Languages.Blocks)
local Kit = require(script.Parent.Kit)
local T = Kit.Theme
local New = Kit.New

local BE = {}
BE.__index = BE

local ROW_H = 36
local INDENT = 22

-- split "turn pin {pin} {level}" into { "turn pin ", {field="pin"}, " ", {field="level"} }
local function tokens(label: string)
	local out = {}
	local pos = 1
	while true do
		local a, b, name = string.find(label, "{(%w+)}", pos)
		if not a then break end
		if a > pos then table.insert(out, string.sub(label, pos, a - 1)) end
		table.insert(out, { field = name })
		pos = b + 1
	end
	if pos <= #label then table.insert(out, string.sub(label, pos)) end
	return out
end

local function plainLabel(def, target): string
	return (string.gsub(def.label, "{(%w+)}", function(k)
		local v = def.fields[k] and Blocks.Field(def, k, target).default
		return tostring(v)
	end))
end

-- opts (all optional): target = "clite" | "pylite"; read() -> the program text the blocks live in;
-- write(text, now) stores it; run() uploads / runs it; runNote = status text while running
function BE.new(parent: Instance, s, opts)
	local self = setmetatable({}, BE)
	self.s = s
	opts = opts or {}
	self.opts = opts
	self.target = nil
	self.lang = opts.target or "clite"
	self.prog = Blocks.New()
	self.root = New("Frame", { Name = "BlocksEditor", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = parent })
	-- palette
	local pal =
		Kit.Panel({ Name = "Palette", Size = UDim2.new(0, 230, 1, 0), Position = UDim2.new(), AnchorPoint = Vector2.new(), Parent = self.root, Color = T.Bg })
	local list = Kit.Scroll({ Size = UDim2.new(1, -8, 1, -8), Position = UDim2.fromOffset(4, 4), Parent = pal, Gap = 4 })
	local order = 0
	for _, cat in ipairs(Blocks.Categories) do
		order += 1
		Kit.Label({ Text = string.upper(cat), TextSize = 11, Font = T.FontBold, Color = T.Accent2, Order = order, Parent = list })
		local names = {}
		for name, def in pairs(Blocks.Types) do
			if def.category == cat and Blocks.Available(name, self.lang) then table.insert(names, name) end
		end
		table.sort(names)
		for _, name in ipairs(names) do
			local def = Blocks.Types[name]
			order += 1
			local b = Kit.Button({
				Name = "Add_" .. name,
				Text = plainLabel(def, self.lang),
				Size = UDim2.new(1, -8, 0, 30),
				Style = "ghost",
				Order = order,
				Parent = list,
				TextSize = 12,
				OnClick = function()
					self:Add(name)
				end,
			})
			New("Frame", { Size = UDim2.new(0, 4, 1, -8), Position = UDim2.fromOffset(3, 4), BackgroundColor3 = def.color, BorderSizePixel = 0, Parent = b })
		end
	end
	-- toolbar
	local bar = New("Frame", {
		Name = "Bar",
		Size = UDim2.new(1, -240, 0, 38),
		Position = UDim2.fromOffset(238, 0),
		BackgroundTransparency = 1,
		Parent = self.root,
	}, { Kit.List(Enum.FillDirection.Horizontal, 6) })
	Kit.Button({
		Name = "RunBlocks",
		Text = "▶ Upload & Run",
		Style = "good",
		Size = UDim2.fromOffset(140, 34),
		Order = 1,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			Kit.Sound("run")
			self:Push(true)
			if self.opts.run then
				self.opts.run()
			elseif self.s.runCode then
				self.s.runCode()
			end
			self.status.Text = self.opts.runNote or "Running your blocks on the board. Watch the Circuit tab."
		end,
	})
	Kit.Button({
		Name = "ClearBlocks",
		Text = "Clear",
		Style = "danger",
		Size = UDim2.fromOffset(70, 34),
		Order = 2,
		Parent = bar,
		TextSize = 13,
		OnClick = function()
			self.prog = Blocks.New()
			self.target = nil
			self:Changed()
		end,
	})
	self.status = Kit.Label({ Text = "", TextSize = 12, Color = T.Subtext, Size = UDim2.fromOffset(420, 34), Order = 3, Parent = bar })
	-- program
	self.view = Kit.Scroll({
		Name = "Program",
		Size = UDim2.new(1, -240, 1, -44),
		Position = UDim2.fromOffset(238, 42),
		Parent = self.root,
		Gap = 3,
	})
	self:FromServer(true)
	return self
end

-- the list new blocks go into (default: the forever loop)
function BE:Target()
	return self.target or self.prog.loop
end

function BE:Add(t: string)
	if Blocks.Count(self.prog) >= Blocks.MaxBlocks then
		self.status.Text = "That's the most blocks a program can have"
		return
	end
	local b = Blocks.Make(t, self.lang)
	if not b then return end
	table.insert(self:Target(), b)
	self:Changed()
end

function BE:Changed()
	self:Render()
	self:Push(false)
end

-- send the generated CLite to the code editor and the bench (quietly; the server never sees blocks)
function BE:Push(now: boolean)
	local code = Blocks.Generate(self.prog, self.lang)
	self.lastCode = code
	local function send()
		if self.opts.write then
			self.opts.write(code, now)
		elseif self.s.setCode then
			self.s.setCode("clite", code)
		end
	end
	if now then
		send()
		return
	end
	self.pushToken = (self.pushToken or 0) + 1
	local token = self.pushToken
	task.delay(0.8, function()
		if token == self.pushToken then send() end
	end)
end

-- load the blocks stored in the bench's code; typed code leaves the blocks alone and says so
function BE:FromServer(initial: boolean?)
	local code
	if self.opts.read then
		code = self.opts.read() or ""
	else
		code = self.s.state.code and self.s.state.code.clite or ""
	end
	if code == self.lastCode then return end
	local prog = Blocks.FromCode(code, self.lang)
	if prog then
		self.prog = prog
		self.typed = false
	elseif code ~= "" and not string.find(code, "^%s*$") then
		self.typed = true
		if initial then self.prog = Blocks.New() end
	end
	self.target = nil
	self:Render()
end

local function fieldWidget(self, parent, b, name: string, spec, order: number)
	local value = b.f[name]
	if spec.kind == "enum" then
		local btn = Kit.Button({
			Name = "F_" .. name,
			Text = tostring(value),
			Style = "cyan",
			Size = UDim2.fromOffset(math.max(56, #tostring(value) * 8 + 18), 26),
			Order = order,
			Parent = parent,
			TextSize = 12,
			OnClick = function()
				local i = table.find(spec.options, b.f[name]) or 0
				b.f[name] = spec.options[i % #spec.options + 1]
				self:Changed()
			end,
		})
		return btn
	end
	local box = Kit.TextBox({
		Name = "F_" .. name,
		Text = tostring(value),
		Size = UDim2.fromOffset(spec.kind == "text" and 130 or 56, 26),
		Parent = parent,
		Order = order,
		TextSize = 12,
	})
	box.FocusLost:Connect(function()
		local v = Blocks.CleanField(spec, spec.kind == "text" and box.Text or tonumber(box.Text))
		if v ~= b.f[name] then
			b.f[name] = v
			self:Changed()
		else
			box.Text = tostring(v)
		end
	end)
	return box
end

function BE:RenderList(list, depth: number, order, label: string)
	for i, b in ipairs(list) do
		local def = Blocks.Types[b.t]
		order.n += 1
		local row = New("Frame", {
			Name = "Block",
			Size = UDim2.new(1, -12, 0, ROW_H),
			BackgroundColor3 = T.Panel,
			LayoutOrder = order.n,
			Parent = self.view,
		}, { Kit.Corner(6) })
		New("Frame", {
			Size = UDim2.new(0, 5, 1, 0),
			Position = UDim2.fromOffset(depth * INDENT, 0),
			BackgroundColor3 = def.color,
			BorderSizePixel = 0,
			Parent = row,
		})
		local line = New("Frame", {
			Size = UDim2.new(1, -(depth * INDENT + 120), 1, 0),
			Position = UDim2.fromOffset(depth * INDENT + 12, 0),
			BackgroundTransparency = 1,
			Parent = row,
		}, { Kit.List(Enum.FillDirection.Horizontal, 4, nil) })
		local lay = line:FindFirstChildOfClass("UIListLayout")
		if lay then lay.VerticalAlignment = Enum.VerticalAlignment.Center end
		for k, tok in ipairs(tokens(def.label)) do
			if typeof(tok) == "string" then
				Kit.Label({ Text = tok, TextSize = 13, Size = UDim2.fromOffset(#tok * 7 + 4, ROW_H), Order = k, Parent = line })
			else
				fieldWidget(self, line, b, tok.field, Blocks.Field(def, tok.field, self.lang), k)
			end
		end
		-- move / delete
		local tools = New("Frame", {
			Size = UDim2.fromOffset(108, ROW_H),
			Position = UDim2.new(1, -110, 0, 0),
			BackgroundTransparency = 1,
			Parent = row,
		}, { Kit.List(Enum.FillDirection.Horizontal, 3, nil) })
		local function tool(text, name, fn)
			Kit.Button({ Name = name, Text = text, Style = "ghost", Size = UDim2.fromOffset(32, 28), Parent = tools, TextSize = 13, OnClick = fn })
		end
		tool("▲", "Up", function()
			if i > 1 then
				list[i], list[i - 1] = list[i - 1], list[i]
				self:Changed()
			end
		end)
		tool("▼", "Down", function()
			if i < #list then
				list[i], list[i + 1] = list[i + 1], list[i]
				self:Changed()
			end
		end)
		tool("✕", "Remove", function()
			table.remove(list, i)
			self.target = nil
			self:Changed()
		end)
		if def.container then
			self:RenderList(b.body, depth + 1, order, "inside " .. plainLabel(def, self.lang))
			if def.elseBranch then
				order.n += 1
				Kit.Label({
					Text = string.rep(" ", (depth + 1) * 4) .. "otherwise:",
					TextSize = 12,
					Font = T.FontBold,
					Color = def.color,
					Size = UDim2.new(1, -12, 0, 20),
					Order = order.n,
					Parent = self.view,
				})
				self:RenderList(b.alt, depth + 1, order, "under otherwise")
			end
		end
	end
	-- "add here" target for this list
	order.n += 1
	local isTarget = self:Target() == list
	-- a holder row, so the button can be indented inside the list layout
	local holder = New("Frame", { Name = "TargetRow", Size = UDim2.new(1, -12, 0, 28), BackgroundTransparency = 1, LayoutOrder = order.n, Parent = self.view })
	Kit.Button({
		Name = "Target",
		Text = (isTarget and "● new blocks go here" or "＋ put new blocks here") .. (label and ("  (" .. label .. ")") or ""),
		Style = isTarget and "primary" or "ghost",
		Size = UDim2.fromOffset(360, 26),
		Position = UDim2.fromOffset(depth * INDENT, 1),
		Parent = holder,
		TextSize = 12,
		OnClick = function()
			self.target = list
			self:Render()
		end,
	})
end

function BE:Render()
	for _, c in ipairs(self.view:GetChildren()) do
		if c:IsA("GuiObject") then c:Destroy() end
	end
	local order = { n = 0 }
	if self.typed then
		order.n += 1
		Kit.Label({
			Text = "This bench's program was typed as code. Adding blocks starts a new program and replaces it.",
			TextSize = 12,
			Color = T.Warn,
			Wrap = true,
			AutoY = true,
			Size = UDim2.new(1, -12, 0, 0),
			Order = order.n,
			Parent = self.view,
		})
	end
	local function header(text)
		order.n += 1
		Kit.Label({ Text = text, Font = T.FontBold, TextSize = 13, Color = T.Accent2, Size = UDim2.new(1, -12, 0, 24), Order = order.n, Parent = self.view })
	end
	header("WHEN THE BOARD STARTS (once)")
	self:RenderList(self.prog.setup, 0, order, nil)
	header("THEN FOREVER (over and over)")
	self:RenderList(self.prog.loop, 0, order, nil)
	local n = Blocks.Count(self.prog)
	self.status.Text = n == 0 and "Pick blocks on the left. They go where the purple bar is." or string.format("%d block%s", n, n == 1 and "" or "s")
	if self.typed and n > 0 then self.typed = false end
end

function BE:Destroy()
	self.root:Destroy()
end

return BE
