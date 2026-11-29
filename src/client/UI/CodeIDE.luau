-- CircuitVerse CodeIDE: reusable code editor + console used by the embedded (CLite), Pi (PyLite),
-- FPGA (VeriLite) and CPU (OHM-8 assembly) stations.
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local API = require(OW.Simulation.HardwareAPI)
local Kit = require(script.Parent.Kit)
local T = Kit.Theme
local New = Kit.New

local IDE = {}
IDE.__index = IDE

local KEYWORDS = {
	clite = {
		"void",
		"int",
		"long",
		"float",
		"double",
		"bool",
		"boolean",
		"byte",
		"char",
		"unsigned",
		"const",
		"struct",
		"String",
		"if",
		"else",
		"for",
		"while",
		"do",
		"switch",
		"case",
		"default",
		"break",
		"continue",
		"return",
		"true",
		"false",
		"HIGH",
		"LOW",
		"INPUT",
		"OUTPUT",
		"INPUT_PULLUP",
		"uint8_t",
		"uint16_t",
		"uint32_t",
	},
	pylite = {
		"def",
		"if",
		"elif",
		"else",
		"for",
		"while",
		"in",
		"return",
		"break",
		"continue",
		"pass",
		"and",
		"or",
		"not",
		"import",
		"from",
		"as",
		"True",
		"False",
		"None",
		"try",
		"except",
		"finally",
		"global",
	},
	verilite = {
		"module",
		"endmodule",
		"input",
		"output",
		"wire",
		"reg",
		"integer",
		"assign",
		"always",
		"initial",
		"begin",
		"end",
		"if",
		"else",
		"case",
		"endcase",
		"default",
		"posedge",
		"negedge",
		"parameter",
		"localparam",
		"for",
	},
	asm = { "NOP", "LDA", "LDI", "STA", "ADD", "SUB", "ADI", "AND", "OR", "XOR", "JMP", "JZ", "JC", "OUT", "IN", "HLT", ".byte", ".org" },
}
local COMMENT = { clite = "//", pylite = "#", verilite = "//", asm = ";" }

local function escape(s: string): string
	return (string.gsub(string.gsub(string.gsub(s, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"))
end

-- RichText syntax highlighting (line by line, keeps exact character layout)
function IDE.Highlight(src: string, lang: string): string
	local kw = {}
	for _, k in ipairs(KEYWORDS[lang] or {}) do
		kw[k] = true
	end
	local cmt = COMMENT[lang]
	local out = {}
	for lineText in string.gmatch(src .. "\n", "(.-)\n") do
		local code, comment = lineText, ""
		local ci = string.find(lineText, cmt, 1, true)
		if ci then
			code = string.sub(lineText, 1, ci - 1)
			comment = string.sub(lineText, ci)
		end
		local buf = {}
		local i = 1
		while i <= #code do
			local ch = string.sub(code, i, i)
			if ch == '"' or ch == "'" then
				local e = string.find(code, ch, i + 1, true) or #code
				table.insert(buf, '<font color="#86EFAC">' .. escape(string.sub(code, i, e)) .. "</font>")
				i = e + 1
			elseif string.match(ch, "[%a_%.%$]") then
				local word = string.match(code, "^[%w_%.%$]+", i)
				local base = string.match(word, "^[%a_%$][%w_%$]*") or word
				if kw[word] or kw[base] then
					table.insert(buf, '<font color="#C4B5FD">' .. escape(word) .. "</font>")
				elseif string.sub(code, i + #word, i + #word) == "(" then
					table.insert(buf, '<font color="#67E8F9">' .. escape(word) .. "</font>")
				else
					table.insert(buf, escape(word))
				end
				i += #word
			elseif string.match(ch, "%d") then
				local num = string.match(code, "^[%w'%.]+", i)
				table.insert(buf, '<font color="#FCD34D">' .. escape(num) .. "</font>")
				i += #num
			else
				table.insert(buf, escape(ch))
				i += 1
			end
		end
		if comment ~= "" then table.insert(buf, '<font color="#6B7280">' .. escape(comment) .. "</font>") end
		table.insert(out, table.concat(buf))
	end
	table.remove(out)
	return table.concat(out, "\n")
end

-- opts = { lang, title, source, templates = {{name, code}}, onChange(text), onRun(), onStop(), onCompile(), onStep(), onContinue(),
--          docs = list, extraButtons = {{text, fn, style}}, consoleTitle, onConsoleInput(text) }
function IDE.new(parent: Instance, opts)
	local self = setmetatable({}, IDE)
	self.opts = opts
	self.lang = opts.lang
	self.breakpoints = {}
	self.root = New("Frame", { Name = "IDE", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = parent })
	-- toolbar
	local bar = New("Frame", { Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1, Parent = self.root }, { Kit.List(Enum.FillDirection.Horizontal, 5) })
	Kit.Label({ Text = opts.title or "Editor", Font = T.FontBold, TextSize = 14, Size = UDim2.fromOffset(170, 36), Parent = bar, Order = 0 })
	local function btn(text, style, order, fn)
		return Kit.Button({
			Text = text,
			Size = UDim2.fromOffset(math.max(70, #text * 8 + 18), 32),
			Style = style,
			Order = order,
			Parent = bar,
			TextSize = 13,
			OnClick = fn,
		})
	end
	if opts.onCompile then btn("✓ Verify", "ghost", 1, function()
		Kit.Sound("compile")
		opts.onCompile()
	end) end
	if opts.onRun then btn("▶ Upload & Run", "good", 2, function()
		Kit.Sound("run")
		opts.onRun()
	end) end
	if opts.onStop then btn("■ Stop", "danger", 3, opts.onStop) end
	if opts.onStep then btn("⤼ Step", "ghost", 4, opts.onStep) end
	if opts.onContinue then btn("⏵ Continue", "ghost", 5, opts.onContinue) end
	for i, b in ipairs(opts.extraButtons or {}) do
		btn(b[1], b[3] or "ghost", 10 + i, b[2])
	end
	if opts.templates and #opts.templates > 0 then
		local idx = 0
		btn("Templates ▾", "ghost", 20, function()
			idx = idx % #opts.templates + 1
			local tpl = opts.templates[idx]
			self:SetText(tpl[2])
			self:Status("Loaded template: " .. tpl[1], T.Accent2)
			if opts.onChange then opts.onChange(self:GetText()) end
		end)
	end
	self.statusLabel = Kit.Label({ Text = "", TextSize = 12, Color = T.Subtext, Size = UDim2.fromOffset(260, 36), Order = 30, Parent = bar, Truncate = true })
	-- editor
	local hasDocs = opts.docs ~= nil
	local edW = hasDocs and -250 or 0
	local editor = Kit.Panel({
		Name = "Editor",
		Size = UDim2.new(1, edW, 0.62, -40),
		Position = UDim2.fromOffset(0, 40),
		AnchorPoint = Vector2.new(0, 0),
		Parent = self.root,
		Color = Color3.fromRGB(13, 14, 20),
		Clip = true,
	})
	local scroll = New("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = T.Accent,
		AutomaticCanvasSize = Enum.AutomaticSize.XY,
		CanvasSize = UDim2.new(),
		Parent = editor,
	})
	self.gutter = New("TextButton", {
		Name = "Gutter",
		Size = UDim2.fromOffset(44, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Color3.fromRGB(18, 19, 27),
		Text = "",
		Font = T.Mono,
		TextSize = 15,
		TextColor3 = Color3.fromRGB(90, 96, 120),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextYAlignment = Enum.TextYAlignment.Top,
		AutoButtonColor = false,
		RichText = true,
		Parent = scroll,
	}, { New("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingRight = UDim.new(0, 6) }) })
	self.highlight = New("TextLabel", {
		Name = "Highlight",
		Size = UDim2.new(1, -54, 0, 0),
		Position = UDim2.fromOffset(52, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
		Font = T.Mono,
		TextSize = 15,
		TextColor3 = T.Text,
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "",
		Parent = scroll,
	}, { New("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingLeft = UDim.new(0, 2) }) })
	self.box = New("TextBox", {
		Name = "Code",
		Size = UDim2.new(1, -54, 0, 0),
		Position = UDim2.fromOffset(52, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
		Font = T.Mono,
		TextSize = 15,
		TextColor3 = T.Text,
		TextTransparency = 1,
		MultiLine = true,
		ClearTextOnFocus = false,
		Text = opts.source or "",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = scroll,
		ZIndex = 2,
	}, { New("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingLeft = UDim.new(0, 2) }) })
	self.box:GetPropertyChangedSignal("Text"):Connect(function()
		local t = self.box.Text
		if string.find(t, "\t") then
			self.box.Text = string.gsub(t, "\t", "    ")
			return
		end
		self:Refresh()
		if opts.onChange then opts.onChange(t) end
	end)
	-- gutter click toggles breakpoints (line from mouse Y)
	self.gutter.Activated:Connect(function(input)
		-- the activating input's position works for mouse, touch and VR pointers (gamepad has none: skip)
		if not input or input.UserInputType == Enum.UserInputType.Gamepad1 then return end
		local y = input.Position.Y - self.gutter.AbsolutePosition.Y - 8
		local lineNo = math.floor(y / 15) + 1
		self.breakpoints[lineNo] = not self.breakpoints[lineNo] or nil
		self:Refresh()
		if opts.onBreakpoints then opts.onBreakpoints(self.breakpoints) end
	end)
	-- console
	local console = Kit.Panel({
		Name = "Console",
		Size = UDim2.new(1, edW, 0.38, -6),
		Position = UDim2.new(0, 0, 0.62, 6),
		AnchorPoint = Vector2.new(0, 0),
		Parent = self.root,
		Color = Color3.fromRGB(10, 11, 16),
	})
	Kit.Label({
		Text = opts.consoleTitle or "SERIAL MONITOR",
		Font = T.FontBold,
		TextSize = 11,
		Color = T.Accent2,
		Size = UDim2.new(1, -16, 0, 20),
		Position = UDim2.fromOffset(10, 4),
		Parent = console,
	})
	self.consoleScroll = New("ScrollingFrame", {
		Size = UDim2.new(1, -16, 1, opts.onConsoleInput and -62 or -28),
		Position = UDim2.fromOffset(8, 24),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 5,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Parent = console,
	})
	self.consoleText = New("TextLabel", {
		Size = UDim2.new(1, -8, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = T.Mono,
		TextSize = 13,
		TextColor3 = Color3.fromRGB(190, 242, 210),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		RichText = true,
		Text = "",
		Parent = self.consoleScroll,
	})
	if opts.onConsoleInput then
		local input = Kit.TextBox({
			Placeholder = opts.inputPlaceholder or "Send to serial…",
			Size = UDim2.new(1, -16, 0, 30),
			Position = UDim2.new(0, 8, 1, -36),
			Parent = console,
			Mono = true,
			TextSize = 13,
		})
		input.FocusLost:Connect(function(enter)
			if enter and input.Text ~= "" then
				opts.onConsoleInput(input.Text)
				input.Text = ""
				input:CaptureFocus()
			end
		end)
		self.consoleInput = input
	end
	-- docs / debugger side panel
	if hasDocs then
		local side = Kit.Panel({
			Name = "Docs",
			Size = UDim2.new(0, 242, 1, -40),
			Position = UDim2.new(1, 0, 0, 40),
			AnchorPoint = Vector2.new(1, 0),
			Parent = self.root,
			Color = T.Bg,
		})
		Kit.Label({
			Text = "VARIABLES",
			Font = T.FontBold,
			TextSize = 11,
			Color = T.Accent2,
			Size = UDim2.new(1, -16, 0, 20),
			Position = UDim2.fromOffset(10, 4),
			Parent = side,
		})
		self.varsText = Kit.Label({
			Text = "(pause at a breakpoint to inspect)",
			TextSize = 12,
			Font = T.Mono,
			Color = T.Subtext,
			Wrap = true,
			Size = UDim2.new(1, -16, 0, 120),
			Position = UDim2.fromOffset(10, 24),
			AlignY = Enum.TextYAlignment.Top,
			Parent = side,
		})
		Kit.Label({
			Text = "API REFERENCE",
			Font = T.FontBold,
			TextSize = 11,
			Color = T.Accent2,
			Size = UDim2.new(1, -16, 0, 20),
			Position = UDim2.fromOffset(10, 150),
			Parent = side,
		})
		local ds = Kit.Scroll({ Size = UDim2.new(1, -12, 1, -178), Position = UDim2.fromOffset(6, 172), Parent = side, Gap = 6 })
		for i, d in ipairs(opts.docs) do
			Kit.Label({
				Text = "<font color='#67E8F9'>" .. escape(d[1]) .. "</font>\n" .. escape(d[2]),
				Rich = true,
				TextSize = 12,
				Wrap = true,
				AutoY = true,
				Size = UDim2.new(1, -8, 0, 0),
				Order = i,
				Parent = ds,
				Color = T.Subtext,
			})
		end
	end
	self.errorLine = nil
	self.pausedLine = nil
	self:Refresh()
	return self
end

function IDE:GetText(): string
	return self.box.Text
end
function IDE:SetText(t: string)
	self.box.Text = t
	self:Refresh()
end

function IDE:Refresh()
	local text = self.box.Text
	self.highlight.Text = IDE.Highlight(text, self.lang)
	local n = select(2, string.gsub(text, "\n", "")) + 1
	local nums = {}
	for i = 1, n do
		local s = tostring(i)
		if self.breakpoints[i] then s = "<font color='#F87171'>●</font> " .. s end
		if i == self.errorLine then s = "<font color='#F87171'>" .. s .. "</font>" end
		if i == self.pausedLine then s = "<font color='#FBBF24'>▶</font>" .. s end
		nums[i] = s
	end
	self.gutter.Text = table.concat(nums, "\n")
end

function IDE:Status(text: string, color: Color3?)
	self.statusLabel.Text = text
	self.statusLabel.TextColor3 = color or T.Subtext
end

function IDE:SetError(err)
	if err then
		self.errorLine = err.line
		self:Status("Line " .. tostring(err.line) .. ": " .. tostring(err.msg), T.Bad)
		self:Print("<font color='#F87171'>error (line " .. tostring(err.line) .. "): " .. escape(tostring(err.msg)) .. "</font>")
	else
		self.errorLine = nil
	end
	self:Refresh()
end

function IDE:SetPaused(line: number?, vars)
	self.pausedLine = line
	if self.varsText then
		if vars then
			local lines = {}
			for i, v in ipairs(vars) do
				if i > 18 then break end
				table.insert(lines, v.name .. " = " .. v.value)
			end
			self.varsText.Text = #lines > 0 and table.concat(lines, "\n") or "(no variables)"
		else
			self.varsText.Text = "(pause at a breakpoint to inspect)"
		end
	end
	self:Refresh()
end

local consoleLines = 200
function IDE:Print(line: string)
	self.lines = self.lines or {}
	table.insert(self.lines, line)
	while #self.lines > consoleLines do
		table.remove(self.lines, 1)
	end
	self.consoleText.Text = table.concat(self.lines, "\n")
	self.consoleScroll.CanvasPosition = Vector2.new(0, 1e6)
end

function IDE:SetConsole(lines: { string })
	self.lines = table.clone(lines)
	self.consoleText.Text = table.concat(self.lines, "\n")
	self.consoleScroll.CanvasPosition = Vector2.new(0, 1e6)
end

function IDE:ClearConsole()
	self.lines = {}
	self.consoleText.Text = ""
end

IDE.Escape = escape
IDE.Docs = API.Docs
return IDE
