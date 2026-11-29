-- CircuitVerse builder helpers (Edit-mode world construction; not shipped to clients).
local U = {}

U.Palette = {
	Floor = Color3.fromRGB(38, 40, 48),
	FloorLab = Color3.fromRGB(44, 47, 58),
	Wall = Color3.fromRGB(214, 216, 222),
	WallDark = Color3.fromRGB(58, 61, 74),
	Trim = Color3.fromRGB(28, 29, 36),
	Accent = Color3.fromRGB(139, 92, 246),
	Accent2 = Color3.fromRGB(34, 211, 238),
	Bench = Color3.fromRGB(226, 226, 230),
	BenchTop = Color3.fromRGB(46, 52, 64),
	Metal = Color3.fromRGB(150, 155, 165),
	Black = Color3.fromRGB(24, 24, 28),
	Glass = Color3.fromRGB(170, 210, 230),
}

function U.Part(parent: Instance, props)
	local p = Instance.new(props.ClassName or "Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in pairs(props) do
		if k ~= "ClassName" and k ~= "CF" then (p :: any)[k] = v end
	end
	if props.CF then p.CFrame = props.CF end
	p.Parent = parent
	return p
end

function U.Folder(parent: Instance, name: string)
	local f = parent:FindFirstChild(name)
	if f then f:Destroy() end
	f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

function U.Model(parent: Instance, name: string)
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

-- A surface label (signage, screens). face defaults to Front.
function U.Label(part: BasePart, text: string, opts)
	opts = opts or {}
	local gui = Instance.new("SurfaceGui")
	gui.Face = opts.face or Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = opts.pps or 40
	gui.LightInfluence = opts.light or 0
	gui.Brightness = opts.brightness or 1.4
	gui.Parent = part
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = opts.bg or Color3.fromRGB(18, 19, 28)
	frame.BackgroundTransparency = opts.bgT or 0
	frame.BorderSizePixel = 0
	frame.Parent = gui
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(0.92, opts.sub and 0.55 or 0.8)
	t.Position = UDim2.fromScale(0.04, opts.sub and 0.08 or 0.1)
	t.BackgroundTransparency = 1
	t.Text = text
	t.TextScaled = true
	t.Font = opts.font or Enum.Font.GothamBold
	t.TextColor3 = opts.color or Color3.fromRGB(235, 236, 245)
	t.TextXAlignment = opts.align or Enum.TextXAlignment.Center
	t.Parent = frame
	if opts.sub then
		local s = Instance.new("TextLabel")
		s.Size = UDim2.fromScale(0.92, 0.28)
		s.Position = UDim2.fromScale(0.04, 0.65)
		s.BackgroundTransparency = 1
		s.Text = opts.sub
		s.TextScaled = true
		s.Font = Enum.Font.Gotham
		s.TextColor3 = opts.subColor or Color3.fromRGB(34, 211, 238)
		s.TextXAlignment = t.TextXAlignment
		s.Parent = frame
	end
	if opts.stripe then
		local st = Instance.new("Frame")
		st.Size = UDim2.new(1, 0, 0, 6)
		st.Position = UDim2.new(0, 0, 1, -6)
		st.BorderSizePixel = 0
		st.BackgroundColor3 = opts.stripe
		st.Parent = frame
	end
	return gui
end

-- Room shell: floor, 4 walls with an opening (door) on one side, ceiling strip lights.
-- door = "N" | "S" | "E" | "W", doorWidth in studs.
function U.Room(parent: Instance, name: string, cx: number, cz: number, w: number, d: number, opts)
	opts = opts or {}
	local m = U.Model(parent, name)
	local H = opts.height or 18
	U.Part(m, {
		Name = "Floor",
		Size = Vector3.new(w, 1, d),
		CF = CFrame.new(cx, -0.5, cz),
		Color = opts.floor or U.Palette.FloorLab,
		Material = Enum.Material.Concrete,
	})
	local function wall(side, len, cf)
		local doorW = (opts.doors and opts.doors[side]) or 0
		if doorW <= 0 then
			U.Part(m, {
				Name = "Wall" .. side,
				Size = Vector3.new(len, H, 1),
				CF = cf * CFrame.new(0, H / 2, 0),
				Color = opts.wall or U.Palette.Wall,
				Material = Enum.Material.SmoothPlastic,
			})
		else
			local seg = (len - doorW) / 2
			U.Part(m, {
				Name = "Wall" .. side .. "A",
				Size = Vector3.new(seg, H, 1),
				CF = cf * CFrame.new(-(doorW / 2 + seg / 2), H / 2, 0),
				Color = opts.wall or U.Palette.Wall,
			})
			U.Part(m, {
				Name = "Wall" .. side .. "B",
				Size = Vector3.new(seg, H, 1),
				CF = cf * CFrame.new(doorW / 2 + seg / 2, H / 2, 0),
				Color = opts.wall or U.Palette.Wall,
			})
			U.Part(m, {
				Name = "Lintel" .. side,
				Size = Vector3.new(doorW, H - 12, 1),
				CF = cf * CFrame.new(0, 12 + (H - 12) / 2, 0),
				Color = opts.wall or U.Palette.Wall,
			})
			-- accent door frame
			U.Part(m, {
				Name = "Frame" .. side,
				Size = Vector3.new(doorW + 1, 0.6, 1.4),
				CF = cf * CFrame.new(0, 12.3, 0),
				Color = opts.accent or U.Palette.Accent,
				Material = Enum.Material.Neon,
			})
		end
		-- skirting trim
		U.Part(m, { Name = "Trim" .. side, Size = Vector3.new(len, 0.8, 1.2), CF = cf * CFrame.new(0, 0.4, 0), Color = U.Palette.Trim, CanCollide = false })
	end
	wall("N", w, CFrame.new(cx, 0, cz - d / 2))
	wall("S", w, CFrame.new(cx, 0, cz + d / 2))
	wall("W", d, CFrame.new(cx - w / 2, 0, cz) * CFrame.Angles(0, math.pi / 2, 0))
	wall("E", d, CFrame.new(cx + w / 2, 0, cz) * CFrame.Angles(0, math.pi / 2, 0))
	if not opts.noCeiling then
		U.Part(m, {
			Name = "Ceiling",
			Size = Vector3.new(w, 1, d),
			CF = CFrame.new(cx, H + 0.5, cz),
			Color = Color3.fromRGB(30, 31, 38),
			Material = Enum.Material.SmoothPlastic,
		})
		-- light strips (one light source per strip keeps the light count low)
		local strips = math.max(1, math.floor(w / 24))
		for i = 1, strips do
			local x = cx - w / 2 + (i - 0.5) * (w / strips)
			local strip = U.Part(m, {
				Name = "LightStrip",
				Size = Vector3.new(1.2, 0.3, d * 0.7),
				CF = CFrame.new(x, H - 0.1, cz),
				Color = Color3.fromRGB(240, 244, 255),
				Material = Enum.Material.Neon,
				CanCollide = false,
			})
			local light = Instance.new("SurfaceLight")
			light.Face = Enum.NormalId.Bottom
			light.Range = 26
			light.Angle = 110
			light.Brightness = 1.6
			light.Color = Color3.fromRGB(235, 240, 255)
			light.Shadows = i == 1
			light.Parent = strip
		end
	end
	return m
end

function U.Sign(parent: Instance, text: string, sub: string?, cf: CFrame, size: Vector2, accent: Color3?)
	local p = U.Part(parent, { Name = "Sign", Size = Vector3.new(size.X, size.Y, 0.3), CF = cf, Color = Color3.fromRGB(18, 19, 28), CanCollide = false })
	U.Label(p, text, { sub = sub, stripe = accent or U.Palette.Accent, align = Enum.TextXAlignment.Left })
	return p
end

return U
