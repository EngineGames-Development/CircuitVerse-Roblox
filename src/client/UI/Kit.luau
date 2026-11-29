-- CircuitVerse UI Kit: the design system. Dark engineering-IDE look, purple primary, cyan secondary,
-- grid motifs, technical typography. Every screen is built from these helpers so the whole game
-- shares one visual language.
local TweenService = game:GetService("TweenService")

local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Config = require(OW.Shared.Config)
local T = Config.Theme

local Kit = {}
Kit.Theme = T

function Kit.New(className: string, props, children)
	local inst = Instance.new(className)
	for k, v in pairs(props or {}) do
		if k ~= "Parent" then (inst :: any)[k] = v end
	end
	for _, c in ipairs(children or {}) do
		c.Parent = inst
	end
	if props and props.Parent then inst.Parent = props.Parent end
	return inst
end
local New = Kit.New

function Kit.Corner(r: number?)
	return New("UICorner", { CornerRadius = UDim.new(0, r or 8) })
end
function Kit.Stroke(color: Color3?, t: number?)
	return New("UIStroke", { Color = color or T.Stroke, Thickness = t or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end
function Kit.Pad(p: number?)
	local u = UDim.new(0, p or 10)
	return New("UIPadding", { PaddingLeft = u, PaddingRight = u, PaddingTop = u, PaddingBottom = u })
end
function Kit.List(dir, pad: number?, align)
	return New("UIListLayout", {
		FillDirection = dir or Enum.FillDirection.Vertical,
		Padding = UDim.new(0, pad or 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
	})
end

function Kit.Gradient(a: Color3, b: Color3, rot: number?)
	return New("UIGradient", { Color = ColorSequence.new(a, b), Rotation = rot or 90 })
end

-- sound hooks (ids are configured in AudioController; silent if not configured)
Kit.Click = function() end
Kit.Hover = function() end
-- named sound hook (set by Main to Audio.Play); a no-op until then
Kit.Sound = function(_kind: string) end

function Kit.Panel(props)
	local f = New("Frame", {
		Name = props.Name or "Panel",
		Size = props.Size or UDim2.fromScale(0.5, 0.5),
		Position = props.Position or UDim2.fromScale(0.5, 0.5),
		AnchorPoint = props.AnchorPoint or Vector2.new(0.5, 0.5),
		BackgroundColor3 = props.Color or T.Panel,
		BorderSizePixel = 0,
		BackgroundTransparency = props.Transparency or 0.04,
		Visible = props.Visible ~= false,
		ZIndex = props.ZIndex or 1,
		Parent = props.Parent,
		ClipsDescendants = props.Clip == true,
	}, { Kit.Corner(props.Radius or 12), Kit.Stroke(props.StrokeColor, 1) })
	if props.Grid and Kit.GridImage then
		-- subtle engineering grid motif (image uploaded from assets/textures/ui_grid.png, see ASSET_CATALOG.md)
		New("ImageLabel", {
			Name = "Grid",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Image = Kit.GridImage,
			ImageTransparency = 0.92,
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(32, 32),
			ZIndex = f.ZIndex,
			Parent = f,
		})
	end
	return f
end

function Kit.Label(props)
	return New("TextLabel", {
		Name = props.Name or "Label",
		Size = props.Size or UDim2.new(1, 0, 0, 20),
		Position = props.Position,
		AnchorPoint = props.AnchorPoint,
		BackgroundTransparency = 1,
		Text = props.Text or "",
		TextColor3 = props.Color or T.Text,
		Font = props.Font or T.Font,
		TextSize = props.TextSize or 15,
		TextXAlignment = props.AlignX or Enum.TextXAlignment.Left,
		TextYAlignment = props.AlignY or Enum.TextYAlignment.Center,
		TextWrapped = props.Wrap == true,
		RichText = props.Rich == true,
		LayoutOrder = props.Order or 0,
		Parent = props.Parent,
		TextTruncate = props.Truncate and Enum.TextTruncate.AtEnd or Enum.TextTruncate.None,
		AutomaticSize = props.AutoY and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,
		ZIndex = props.ZIndex or 1,
	})
end

function Kit.Button(props)
	local style = props.Style or "primary"
	local base = (style == "primary" and T.Accent)
		or (style == "cyan" and Color3.fromRGB(8, 145, 178))
		or (style == "danger" and Color3.fromRGB(185, 28, 28))
		or (style == "good" and Color3.fromRGB(5, 150, 105))
		or T.Panel2
	local b = New("TextButton", {
		Name = props.Name or "Button",
		Size = props.Size or UDim2.fromOffset(120, 34),
		Position = props.Position,
		AnchorPoint = props.AnchorPoint,
		BackgroundColor3 = base,
		Text = props.Text or "",
		TextColor3 = Color3.new(1, 1, 1),
		Font = T.FontBold,
		TextSize = props.TextSize or 14,
		AutoButtonColor = false,
		LayoutOrder = props.Order or 0,
		Parent = props.Parent,
		ZIndex = props.ZIndex or 1,
		TextWrapped = true,
	}, { Kit.Corner(props.Radius or 8) })
	if style == "ghost" then
		Kit.Stroke(T.Stroke).Parent = b
		b.TextColor3 = T.Text
	end
	b.MouseEnter:Connect(function()
		Kit.Hover()
		TweenService:Create(b, TweenInfo.new(0.12), { BackgroundColor3 = base:Lerp(Color3.new(1, 1, 1), 0.12) }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.12), { BackgroundColor3 = base }):Play()
	end)
	if props.OnClick then b.Activated:Connect(function()
		Kit.Click()
		props.OnClick()
	end) end
	return b
end

function Kit.TextBox(props)
	local box = New("TextBox", {
		Name = props.Name or "Input",
		Size = props.Size or UDim2.new(1, 0, 0, 32),
		Position = props.Position,
		BackgroundColor3 = T.Bg,
		Text = props.Text or "",
		PlaceholderText = props.Placeholder or "",
		PlaceholderColor3 = T.Subtext,
		TextColor3 = T.Text,
		Font = props.Mono and T.Mono or T.Font,
		TextSize = props.TextSize or 15,
		ClearTextOnFocus = false,
		MultiLine = props.Multi == true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = props.Multi and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
		LayoutOrder = props.Order or 0,
		Parent = props.Parent,
		ZIndex = props.ZIndex or 1,
	}, { Kit.Corner(6), Kit.Stroke(), Kit.Pad(props.Multi and 8 or 6) })
	return box
end

function Kit.Scroll(props)
	local s = New("ScrollingFrame", {
		Name = props.Name or "Scroll",
		Size = props.Size or UDim2.fromScale(1, 1),
		Position = props.Position,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 5,
		ScrollBarImageColor3 = T.Accent,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = props.AutoX and Enum.AutomaticSize.XY or Enum.AutomaticSize.Y,
		Parent = props.Parent,
		ZIndex = props.ZIndex or 1,
		LayoutOrder = props.Order or 0,
		ScrollingDirection = props.AutoX and Enum.ScrollingDirection.XY or Enum.ScrollingDirection.Y,
	})
	if not props.NoList then
		local l = Kit.List(props.Dir, props.Gap or 6)
		l.Parent = s
	end
	return s
end

-- Tab bar: tabs = { {id, label} }; returns frame, setActive(id)
function Kit.Tabs(parent: Instance, tabs, onSelect, props)
	props = props or {}
	local bar = New(
		"Frame",
		{ Name = "Tabs", Size = props.Size or UDim2.new(1, 0, 0, 34), Position = props.Position, BackgroundTransparency = 1, Parent = parent },
		{ Kit.List(Enum.FillDirection.Horizontal, 4) }
	)
	local buttons = {}
	local function setActive(id)
		for tid, b in pairs(buttons) do
			b.BackgroundColor3 = tid == id and T.Accent or T.Panel2
			b.TextColor3 = tid == id and Color3.new(1, 1, 1) or T.Subtext
		end
	end
	for i, t in ipairs(tabs) do
		local b = New("TextButton", {
			Name = t[1],
			Size = UDim2.new(0, props.TabWidth or 110, 1, 0),
			BackgroundColor3 = T.Panel2,
			Text = t[2],
			Font = T.FontBold,
			TextSize = 13,
			TextColor3 = T.Subtext,
			AutoButtonColor = false,
			LayoutOrder = i,
			Parent = bar,
		}, { Kit.Corner(6) })
		buttons[t[1]] = b
		b.Activated:Connect(function()
			Kit.Click()
			setActive(t[1])
			onSelect(t[1])
		end)
	end
	return bar, setActive, buttons
end

-- Modal window with title bar and close button.
-- Open windows, newest last: gamepad B closes the newest, and a new window takes the gamepad selection.
local windows = {}
local GuiService = game:GetService("GuiService")
local ContextActionService = game:GetService("ContextActionService")
local CLOSE_ACTION = "CVCloseWindow"

local function firstSelectable(root: Instance): GuiObject?
	local best, bestY = nil, math.huge
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("GuiButton") and d.Selectable and d.Visible and d.Name ~= "Shade" and d.Text ~= "✕" then
			local y = d.AbsolutePosition.Y * 10000 + d.AbsolutePosition.X
			if y < bestY then
				best, bestY = d, y
			end
		end
	end
	return best
end

local function updateCloseBinding()
	if #windows > 0 then
		ContextActionService:BindActionAtPriority(CLOSE_ACTION, function(_, state)
			if state ~= Enum.UserInputState.Begin then return Enum.ContextActionResult.Pass end
			local top = windows[#windows]
			if top then top.close() end
			return Enum.ContextActionResult.Sink
		end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.ButtonB)
	else
		ContextActionService:UnbindAction(CLOSE_ACTION)
	end
end

-- Size a window to fit the screen: never larger than the screen minus a margin (phones, small windows).
local function fitSize(screen: ScreenGui, size: UDim2): UDim2
	local abs = screen.AbsoluteSize
	if abs.X <= 0 or abs.Y <= 0 then return size end
	local w0, h0 = size.X.Scale * abs.X + size.X.Offset, size.Y.Scale * abs.Y + size.Y.Offset
	if w0 <= abs.X - 12 and h0 <= abs.Y - 12 then return size end -- fits: keep it (scale sizes keep following the screen)
	return UDim2.fromOffset(math.max(200, math.min(w0, abs.X - 12)), math.max(160, math.min(h0, abs.Y - 12)))
end
Kit.FitSize = fitSize

function Kit.Window(screen: ScreenGui, title: string, size: UDim2, onClose)
	size = fitSize(screen, size)
	local shade = New("TextButton", {
		Name = "Shade",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.45,
		Text = "",
		AutoButtonColor = false,
		Parent = screen,
		ZIndex = 10,
	})
	local win = Kit.Panel({ Name = "Window", Size = size, Parent = shade, ZIndex = 11, Grid = true })
	local head = New(
		"Frame",
		{ Name = "Head", Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = T.Panel2, BorderSizePixel = 0, Parent = win, ZIndex = 12 },
		{ Kit.Corner(12) }
	)
	New(
		"Frame",
		{ Size = UDim2.new(1, 0, 0, 3), Position = UDim2.new(0, 0, 1, -3), BorderSizePixel = 0, BackgroundColor3 = T.Accent, Parent = head, ZIndex = 13 },
		{ Kit.Gradient(T.Accent, T.Accent2, 0) }
	)
	Kit.Label({
		Text = title,
		Font = T.FontBold,
		TextSize = 17,
		Size = UDim2.new(1, -120, 1, 0),
		Position = UDim2.fromOffset(16, 0),
		Parent = head,
		ZIndex = 13,
		Name = "Title",
	})
	local close = Kit.Button({ Text = "✕", Size = UDim2.fromOffset(34, 30), Position = UDim2.new(1, -42, 0, 7), Style = "ghost", Parent = head, ZIndex = 13 })
	local body = New(
		"Frame",
		{ Name = "Body", Size = UDim2.new(1, -20, 1, -56), Position = UDim2.fromOffset(10, 50), BackgroundTransparency = 1, Parent = win, ZIndex = 12 }
	)
	local handle
	local closed = false
	local function destroy()
		if closed then return end
		closed = true
		local i = table.find(windows, handle)
		if i then table.remove(windows, i) end
		updateCloseBinding()
		shade:Destroy()
		if onClose then onClose() end
		-- hand the gamepad selection back to the window below
		local top = windows[#windows]
		if top and Kit.UsingGamepad() then GuiService.SelectedObject = firstSelectable(top.body) or firstSelectable(top.win) end
	end
	close.Activated:Connect(destroy)
	shade.Selectable = false
	win.Size = UDim2.new(size.X.Scale * 0.96, size.X.Offset, size.Y.Scale * 0.96, size.Y.Offset)
	TweenService:Create(win, TweenInfo.new(0.18, Enum.EasingStyle.Quad), { Size = size }):Play()
	handle = { root = shade, win = win, body = body, head = head, close = destroy }
	table.insert(windows, handle)
	updateCloseBinding()
	shade.Destroying:Connect(function()
		-- destroyed from outside (e.g. the screen was cleared)
		if not closed then
			closed = true
			local i = table.find(windows, handle)
			if i then table.remove(windows, i) end
			updateCloseBinding()
		end
	end)
	if Kit.UsingGamepad() then
		task.defer(function()
			if not closed then GuiService.SelectedObject = firstSelectable(body) or firstSelectable(win) end -- content first: the header holds Close / Release
		end)
	end
	return handle
end

-- Press-and-hold that works for mouse, touch and gamepad (A while the button is selected). onUp also runs when
-- the press ends anywhere or the selection moves away, so a held state never sticks.
function Kit.Hold(button: GuiButton, onDown: () -> (), onUp: () -> ())
	local UserInputService = game:GetService("UserInputService")
	local held = nil
	local function up()
		if held then
			held = nil
			onUp()
		end
	end
	button.InputBegan:Connect(function(input)
		if held then return end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch or input.KeyCode == Enum.KeyCode.ButtonA then
			held = input
			onDown()
		end
	end)
	button.InputEnded:Connect(function(input)
		if held and (input == held or input.UserInputType == held.UserInputType and input.KeyCode == held.KeyCode) then up() end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if held and (input == held or input.UserInputType == held.UserInputType and input.KeyCode == held.KeyCode) then up() end
	end)
	button.SelectionLost:Connect(up)
	button.Destroying:Connect(up)
end

-- set by Main from Platform (Kit itself has no dependency on the controllers)
Kit.UsingGamepad = function(): boolean
	return false
end

-- Confirmation dialog
function Kit.Confirm(screen: ScreenGui, title: string, text: string, onYes, yesText: string?)
	local w = Kit.Window(screen, title, UDim2.fromOffset(420, 210))
	Kit.Label({ Text = text, Wrap = true, Size = UDim2.new(1, 0, 0, 90), Parent = w.body, ZIndex = 13, Color = T.Subtext })
	Kit.Button({
		Text = yesText or "Confirm",
		Position = UDim2.new(1, -130, 1, -40),
		Size = UDim2.fromOffset(126, 36),
		Parent = w.body,
		ZIndex = 13,
		OnClick = function()
			w.close()
			onYes()
		end,
	})
	Kit.Button({
		Text = "Cancel",
		Style = "ghost",
		Position = UDim2.new(1, -266, 1, -40),
		Size = UDim2.fromOffset(126, 36),
		Parent = w.body,
		ZIndex = 13,
		OnClick = w.close,
	})
	return w
end

-- Small tag/chip
function Kit.Chip(parent: Instance, text: string, color: Color3?, order: number?)
	local c = New("TextLabel", {
		Size = UDim2.fromOffset(0, 22),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = color or T.Panel2,
		Text = "  " .. text .. "  ",
		TextColor3 = T.Text,
		Font = T.FontBold,
		TextSize = 12,
		LayoutOrder = order or 0,
		Parent = parent,
	}, { Kit.Corner(11) })
	return c
end

-- Progress bar returns setter(fraction)
function Kit.Bar(parent: Instance, size: UDim2, color: Color3?, pos: UDim2?)
	local bg = New("Frame", { Size = size, Position = pos, BackgroundColor3 = T.Bg, BorderSizePixel = 0, Parent = parent }, { Kit.Corner(4) })
	local fill = New(
		"Frame",
		{ Size = UDim2.fromScale(0, 1), BackgroundColor3 = color or T.Accent, BorderSizePixel = 0, Parent = bg },
		{ Kit.Corner(4), Kit.Gradient(color or T.Accent, T.Accent2, 0) }
	)
	return function(f: number)
		TweenService:Create(fill, TweenInfo.new(0.25), { Size = UDim2.fromScale(math.clamp(f, 0, 1), 1) }):Play()
	end, bg
end

return Kit
