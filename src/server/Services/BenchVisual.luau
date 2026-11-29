-- CircuitVerse BenchVisual: renders a bench's circuit onto its physical 3D breadboard so every player
-- in the server sees the build. Components use Blender kit meshes when the kit is installed
-- (ReplicatedStorage.CircuitVerseAssets, see AssetKit) and procedural parts otherwise; wires are curved Beams between
-- hole attachments. Clients add live effects (LED glow, motor spin) on top: see BenchFX.
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Config = require(OW.Shared.Config)
local Registry = require(OW.Shared.ComponentRegistry)
local Model = require(OW.Simulation.CircuitModel)
local AssetKit = require(OW.Shared.AssetKit)

local Visual = {}

local PITCH = 0.25 -- studs between holes
local GAP = 0.3 -- centre channel

-- local offset (studs) of hole (x, y) relative to the breadboard surface centre
function Visual.HoleOffset(x: number, y: number): Vector3
	local cols = Config.Breadboard.Columns
	local px = (x - (cols + 1) / 2) * PITCH
	local rowZ
	if y <= 1 then
		rowZ = -(2.6 + (1 - y) * 0.28)
	elseif y >= 12 then
		rowZ = 2.6 + (y - 12) * 0.28
	elseif y <= 6 then
		rowZ = -GAP / 2 - (6 - y) * PITCH - 0.1
	else
		rowZ = GAP / 2 + (y - 7) * PITCH + 0.1
	end
	return Vector3.new(px, 0, rowZ)
end

local function part(props)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in pairs(props) do
		(p :: any)[k] = v
	end
	return p
end

local function surfaceCF(board: BasePart, offset: Vector3): CFrame
	return board.CFrame * CFrame.new(offset + Vector3.new(0, board.Size.Y / 2, 0))
end

-- Body for one component spanning its pins (procedural, data-driven by category).
local function buildBody(def, comp, pins, board: BasePart, folder: Instance)
	local a, b = pins[1], pins[#pins]
	local pa = Visual.HoleOffset(a.x, a.y)
	local pb = Visual.HoleOffset(b.x, b.y)
	local mid = (pa + pb) / 2
	local span = (pb - pa).Magnitude
	local cfBase = surfaceCF(board, mid)
	-- full column extent of the pins (DIP pin 1 and the last pin share a column, so a/b alone isn't enough)
	local minX, maxX = math.huge, -math.huge
	for _, pin in ipairs(pins) do
		local o = Visual.HoleOffset(pin.x, pin.y)
		minX, maxX = math.min(minX, o.X), math.max(maxX, o.X)
	end
	local dir = span > 0.01 and (pb - pa).Unit or Vector3.xAxis
	local look = CFrame.lookAt(Vector3.zero, Vector3.new(dir.X, 0, dir.Z)) -- local frame along the part
	local cf = cfBase * look
	local h = 0.18
	local body
	local sim = def.sim
	local template = AssetKit.Template(AssetKit.ComponentName(def))
	if template then
		local centre = surfaceCF(board, Vector3.new((minX + maxX) / 2, 0, def.straddle and 0 or mid.Z))
		if def.straddle and def.category == "ic" then
			-- DIP body spans the pin columns, sitting across the centre channel
			body = AssetKit.Fit(template, centre, math.max((maxX - minX) + 0.25, 0.5), 0.02)
			local bsize = AssetKit.Size(body)
			local label = part({ Size = Vector3.new(bsize.X * 0.8, 0.01, 0.3), Transparency = 1, Name = "Label" })
			label.CFrame = centre * CFrame.new(0, bsize.Y + 0.03, 0)
			local gui = Instance.new("SurfaceGui")
			gui.Face = Enum.NormalId.Top
			gui.CanvasSize = Vector2.new(200, 60)
			gui.LightInfluence = 0
			local t = Instance.new("TextLabel")
			t.Size = UDim2.fromScale(1, 1)
			t.BackgroundTransparency = 1
			t.TextColor3 = Color3.fromRGB(200, 200, 205)
			t.Font = Enum.Font.Code
			t.TextScaled = true
			t.Text = string.match(def.name, "^(%S+)") or def.name
			t.Parent = gui
			gui.Parent = label
			label.Parent = body
		elseif sim == "led" then
			body = AssetKit.Fit(template, cfBase, 0.26)
			AssetKit.Tint(body, def.color)
		elseif sim == "button" then
			body = AssetKit.Fit(template, centre, 0.5)
		else
			body = AssetKit.Fit(template, cfBase, 0.32)
		end
	elseif sim == "led" or sim == "rgbled" then
		body = part({
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.32, 0.22, 0.22),
			Color = def.color,
			Material = Enum.Material.Glass,
			Transparency = 0.25,
		})
		body.CFrame = cfBase * CFrame.new(0, 0.28, 0) * CFrame.Angles(0, 0, math.pi / 2)
		local dome =
			part({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.22, 0.22, 0.22), Color = def.color, Material = Enum.Material.Glass, Transparency = 0.25 })
		dome.CFrame = cfBase * CFrame.new(0, 0.44, 0)
		dome.Name = "Dome"
		dome.Parent = body
	elseif sim == "resistor" or sim == "diode" or sim == "zener" or sim == "fuse" or sim == "inductor" then
		body = part({
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(math.max(span * 0.55, 0.3), 0.14, 0.14),
			Color = def.color,
			Material = Enum.Material.SmoothPlastic,
		})
		body.CFrame = cf * CFrame.new(0, h, 0) * CFrame.Angles(0, math.pi / 2, 0)
		-- colour bands from the resistance value (first two digits + multiplier)
		if sim == "resistor" then
			-- selene: allow(mixed_table)
			local bandColors = {
				[0] = Color3.fromRGB(20, 20, 20),
				Color3.fromRGB(120, 70, 30),
				Color3.fromRGB(200, 30, 30),
				Color3.fromRGB(240, 130, 20),
				Color3.fromRGB(240, 220, 30),
				Color3.fromRGB(40, 160, 60),
				Color3.fromRGB(30, 80, 200),
				Color3.fromRGB(130, 50, 180),
				Color3.fromRGB(130, 130, 130),
				Color3.fromRGB(240, 240, 240),
			}
			local r = comp.props.resistance
			local exp = math.max(0, math.floor(math.log10(r)) - 1)
			local digits = math.floor(r / 10 ^ exp + 0.5)
			local d1, d2 = math.floor(digits / 10) % 10, digits % 10
			for i, c in ipairs({ d1, d2, exp }) do
				local band = part({
					Shape = Enum.PartType.Cylinder,
					Size = Vector3.new(0.03, 0.15, 0.15),
					Color = bandColors[c] or bandColors[0],
					Material = Enum.Material.SmoothPlastic,
				})
				band.CFrame = body.CFrame * CFrame.new((i - 2) * 0.07, 0, 0)
				band.Parent = body
			end
		end
	elseif sim == "capacitor" then
		local elec = comp.props.polarized
		body = part({
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(elec and 0.45 or 0.12, elec and 0.3 or 0.22, elec and 0.3 or 0.22),
			Color = def.color,
			Material = Enum.Material.SmoothPlastic,
		})
		body.CFrame = cfBase * CFrame.new(0, elec and 0.32 or 0.2, 0) * CFrame.Angles(0, 0, elec and math.pi / 2 or 0)
	elseif def.straddle and (def.category == "ic") then
		local w = ((maxX - minX) + 0.25)
		body = part({ Size = Vector3.new(math.max(w, 0.5), 0.14, 0.55), Color = def.color, Material = Enum.Material.SmoothPlastic })
		local c0 = surfaceCF(board, Vector3.new((minX + maxX) / 2, 0, 0))
		body.CFrame = c0 * CFrame.new(0, 0.12, 0)
		local notch = part({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.02, 0.1, 0.1), Color = Color3.fromRGB(60, 60, 66) })
		notch.CFrame = body.CFrame * CFrame.new(-body.Size.X / 2 + 0.08, 0.07, 0) * CFrame.Angles(0, 0, math.pi / 2)
		notch.Parent = body
		local label = Instance.new("SurfaceGui")
		label.Face = Enum.NormalId.Top
		label.CanvasSize = Vector2.new(200, 60)
		label.LightInfluence = 0
		local t = Instance.new("TextLabel")
		t.Size = UDim2.fromScale(1, 1)
		t.BackgroundTransparency = 1
		t.TextColor3 = Color3.fromRGB(200, 200, 205)
		t.Font = Enum.Font.Code
		t.TextScaled = true
		t.Text = string.match(def.name, "^(%S+)") or def.name
		t.Parent = label
		label.Parent = body
	elseif sim == "button" then
		body = part({ Size = Vector3.new(0.5, 0.18, 0.5), Color = Color3.fromRGB(40, 40, 44) })
		body.CFrame = surfaceCF(board, Vector3.new((minX + maxX) / 2, 0, 0)) * CFrame.new(0, 0.1, 0)
		local cap = part({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.12, 0.25, 0.25), Color = Color3.fromRGB(220, 60, 60), Name = "Cap" })
		cap.CFrame = body.CFrame * CFrame.new(0, 0.14, 0) * CFrame.Angles(0, 0, math.pi / 2)
		cap.Parent = body
	else
		local size = def.category == "sensor" and Vector3.new(math.max(span + 0.25, 0.4), 0.12, 0.45) or Vector3.new(math.max(span + 0.2, 0.35), 0.25, 0.3)
		body = part({ Size = size, Color = def.color, Material = Enum.Material.SmoothPlastic })
		body.CFrame = cf * CFrame.new(0, h + size.Y / 2 - 0.05, 0) * CFrame.Angles(0, math.pi / 2, 0)
		if def.sim == "load" and def.loadKind == "motor" then
			local shaft = part({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.3, 0.06, 0.06), Color = Color3.fromRGB(200, 200, 210), Name = "Shaft" })
			shaft.CFrame = body.CFrame * CFrame.new(size.X / 2 + 0.15, 0, 0)
			shaft.Parent = body
		end
	end
	body.Name = "Body"
	-- leads down to the holes
	for _, pin in ipairs(pins) do
		local off = Visual.HoleOffset(pin.x, pin.y)
		local lead = part({ Size = Vector3.new(0.035, 0.22, 0.035), Color = Color3.fromRGB(190, 190, 195), Material = Enum.Material.Metal, Name = "Lead" })
		lead.CFrame = surfaceCF(board, off) * CFrame.new(0, 0.1, 0)
		lead.Parent = body
	end
	local holder = Instance.new("Model")
	holder.Name = comp.id
	holder:SetAttribute("CompId", comp.id)
	holder:SetAttribute("CompType", def.id)
	body.Parent = holder
	holder.Parent = folder
	return holder
end

local function anchorFor(board: BasePart, bench: Model, key: string, cache)
	if cache[key] then return cache[key] end
	local att = Instance.new("Attachment")
	local x, y = Model.ParseHole(key)
	if x and y then
		att.CFrame = CFrame.new(Visual.HoleOffset(x, y) + Vector3.new(0, board.Size.Y / 2 + 0.03, 0))
		att.Parent = board
	else
		-- off-board terminal: find a part named after the terminal (e.g. "PSU+" or "PinHeader")
		local name = string.gsub(key, "^c%d+:", "Pin_")
		name = string.gsub(name, ":", "")
		local target = bench:FindFirstChild(name, true) or bench:FindFirstChild("BoardHeader", true) or board
		att.Parent = target:IsA("BasePart") and target or board
		att.Position = Vector3.new(0, (target :: any).Size and (target :: any).Size.Y / 2 or 0, 0)
	end
	att.Name = "W_" .. key
	-- Beam curves follow each attachment's primary axis: point it up so wires arc over the board
	att.Axis = Vector3.yAxis
	att.SecondaryAxis = Vector3.zAxis
	cache[key] = att
	return att
end

function Visual.Render(bench)
	local model: Model = bench.model
	local board = model:FindFirstChild("Breadboard", true)
	if not board or not board:IsA("BasePart") then return end
	local folder = model:FindFirstChild("Build")
	if folder then folder:Destroy() end
	for _, a in ipairs(board:GetChildren()) do
		if a:IsA("Attachment") and string.sub(a.Name, 1, 2) == "W_" then a:Destroy() end
	end
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("Attachment") and string.sub(d.Name, 1, 2) == "W_" then d:Destroy() end
	end
	folder = Instance.new("Folder")
	folder.Name = "Build"
	local circuit = bench.circuit
	for _, comp in pairs(circuit.comps) do
		local def = Registry.Get(comp.type)
		if def and not def.offboard then buildBody(def, comp, Model.PinPoints(comp), board, folder) end
	end
	local cache = {}
	for _, w in pairs(circuit.wires) do
		local a0 = anchorFor(board, model, w.a, cache)
		local a1 = anchorFor(board, model, w.b, cache)
		local beam = Instance.new("Beam")
		beam.Attachment0 = a0
		beam.Attachment1 = a1
		beam.Width0, beam.Width1 = 0.06, 0.06
		beam.Segments = 12
		local dist = (a0.WorldPosition - a1.WorldPosition).Magnitude
		beam.CurveSize0 = math.clamp(dist * 0.35, 0.15, 1.5)
		beam.CurveSize1 = -math.clamp(dist * 0.35, 0.15, 1.5)
		local col = Config.WireColors[w.color] and Config.WireColors[w.color].color or Color3.new(1, 0, 0)
		beam.Color = ColorSequence.new(col)
		beam.LightInfluence = 1
		beam.FaceCamera = true
		beam.Name = w.id
		beam.Parent = folder
	end
	folder.Parent = model
end

return Visual
