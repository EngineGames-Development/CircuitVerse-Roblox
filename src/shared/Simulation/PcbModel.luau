-- CircuitVerse PcbModel: schematic nets, footprint placement, two-layer routing on a 0.1" grid,
-- design-rule checks, connectivity and a simplified manufacturing model.
--   Grid cells hold copper per layer ("T" top, "B" bottom). Through-hole pads exist on both.
--   DRC: shorts (two nets touching a cell), clearance (different nets in 4-adjacent cells on a
--   layer), unrouted connections, parts off the board, overlapping footprints.
local Pcb = {}

-- Footprints: pad offsets in grid units; `size` is the courtyard (w, h) used for overlap tests.
Pcb.Footprints = {
	axial = { pads = { { 0, 0 }, { 4, 0 } }, size = { 5, 1 } },
	radial2 = { pads = { { 0, 0 }, { 2, 0 } }, size = { 3, 2 } },
	led = { pads = { { 0, 0 }, { 2, 0 } }, size = { 3, 2 } },
	to92 = { pads = { { 0, 0 }, { 1, 0 }, { 2, 0 } }, size = { 3, 2 } },
	to220 = { pads = { { 0, 0 }, { 2, 0 }, { 4, 0 } }, size = { 5, 2 } },
	dip8 = { pads = { { 0, 3 }, { 1, 3 }, { 2, 3 }, { 3, 3 }, { 3, 0 }, { 2, 0 }, { 1, 0 }, { 0, 0 } }, size = { 4, 4 } },
	hdr2 = { pads = { { 0, 0 }, { 1, 0 } }, size = { 2, 1 } },
	hdr3 = { pads = { { 0, 0 }, { 1, 0 }, { 2, 0 } }, size = { 3, 1 } },
	hdr4 = { pads = { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 } }, size = { 4, 1 } },
}

-- Design templates for missions. Players can also start a blank board and draw their own nets.
Pcb.Templates = {
	indicator = {
		name = "LED Indicator",
		w = 20,
		h = 12,
		parts = { { ref = "J1", fp = "hdr2", value = "PWR" }, { ref = "R1", fp = "axial", value = "330Ω" }, { ref = "D1", fp = "led", value = "LED" } },
		nets = { VIN = { "J1.1", "R1.1" }, LED_A = { "R1.2", "D1.1" }, GND = { "D1.2", "J1.2" } },
	},
	sensor_breakout = {
		name = "Light Sensor Breakout",
		w = 22,
		h = 14,
		parts = {
			{ ref = "J1", fp = "hdr3", value = "VCC/OUT/GND" },
			{ ref = "R1", fp = "axial", value = "10k" },
			{ ref = "LDR1", fp = "radial2", value = "LDR" },
			{ ref = "C1", fp = "radial2", value = "100n" },
		},
		nets = { VCC = { "J1.1", "R1.1", "C1.1" }, OUT = { "R1.2", "LDR1.1", "J1.2" }, GND = { "LDR1.2", "J1.3", "C1.2" } },
	},
	mcu_board = {
		name = "Minimal MCU Board",
		w = 30,
		h = 20,
		parts = {
			{ ref = "U1", fp = "dip8", value = "MCU" },
			{ ref = "U2", fp = "to220", value = "LDO 5V" },
			{ ref = "C1", fp = "radial2", value = "10µF" },
			{ ref = "C2", fp = "radial2", value = "100n" },
			{ ref = "R1", fp = "axial", value = "330Ω" },
			{ ref = "D1", fp = "led", value = "LED" },
			{ ref = "J1", fp = "hdr4", value = "VIN/GND/IO1/IO2" },
		},
		nets = {
			VIN = { "J1.1", "U2.1", "C1.1" },
			GND = { "J1.2", "U2.2", "C1.2", "C2.2", "U1.4", "D1.2" },
			VCC = { "U2.3", "C2.1", "U1.8" },
			LED = { "U1.5", "R1.1" },
			LED_A = { "R1.2", "D1.1" },
			IO1 = { "U1.6", "J1.3" },
			IO2 = { "U1.7", "J1.4" },
		},
	},
}

Pcb.MaxParts = 40
Pcb.MaxSegments = 600
Pcb.MaxVias = 80

function Pcb.New(templateId: string?)
	local tpl = templateId and Pcb.Templates[templateId]
	local d = {
		template = templateId,
		w = tpl and tpl.w or 24,
		h = tpl and tpl.h or 16,
		layers = 1,
		parts = {}, -- ref -> {ref, fp, value, x, y, rot, placed}
		nets = {}, -- name -> { "REF.pin" }
		segs = {}, -- { layer, x1, y1, x2, y2 }
		vias = {}, -- { x, y }
		manufactured = false,
	}
	if tpl then
		for i, p in ipairs(tpl.parts) do
			d.parts[p.ref] = { ref = p.ref, fp = p.fp, value = p.value, x = 2 + (i - 1) * 3, y = d.h + 3, rot = 0, placed = false }
		end
		for name, pins in pairs(tpl.nets) do
			d.nets[name] = table.clone(pins)
		end
	end
	return d
end

local function rot(dx, dy, r)
	r = r % 4
	if r == 0 then return dx, dy end
	if r == 1 then return -dy, dx end
	if r == 2 then return -dx, -dy end
	return dy, -dx
end

function Pcb.PadPositions(part)
	local fp = Pcb.Footprints[part.fp]
	local out = {}
	for i, p in ipairs(fp.pads) do
		local dx, dy = rot(p[1], p[2], part.rot)
		out[i] = { x = part.x + dx, y = part.y + dy }
	end
	return out
end

function Pcb.AddPart(d, ref: string, fp: string, value: string)
	if not Pcb.Footprints[fp] then return false, "Unknown footprint" end
	if d.parts[ref] then return false, "Reference " .. ref .. " already used" end
	local n = 0
	for _ in pairs(d.parts) do
		n += 1
	end
	if n >= Pcb.MaxParts then return false, "Too many parts" end
	if not string.match(ref, "^[%u][%u%d]?[%u%d]?%d*$") or #ref > 6 then return false, "References look like R1, C2, U1" end
	d.parts[ref] = { ref = ref, fp = fp, value = string.sub(value, 1, 16), x = 2, y = d.h + 3, rot = 0, placed = false }
	return true
end

function Pcb.PlacePart(d, ref: string, x: number, y: number, r: number)
	local p = d.parts[ref]
	if not p then return false, "Unknown part" end
	p.x, p.y, p.rot = math.floor(x), math.floor(y), math.floor(r) % 4
	for _, pad in ipairs(Pcb.PadPositions(p)) do
		if pad.x < 0 or pad.y < 0 or pad.x >= d.w or pad.y >= d.h then
			p.placed = false
			return true, "Part is outside the board outline"
		end
	end
	p.placed = true
	d.manufactured = false
	return true
end

function Pcb.Connect(d, netName: string, pin: string)
	if not string.match(netName, "^[%w_]+$") or #netName > 12 then return false, "Net names use letters, digits and _" end
	local ref, idx = string.match(pin, "^([%w]+)%.(%d+)$")
	local part = ref and d.parts[ref]
	if not part or tonumber(idx) > #Pcb.Footprints[part.fp].pads then return false, "Unknown pin " .. pin end
	for _, pins in pairs(d.nets) do
		local i = table.find(pins, pin)
		if i then table.remove(pins, i) end
	end
	d.nets[netName] = d.nets[netName] or {}
	table.insert(d.nets[netName], pin)
	return true
end

-- Adds an orthogonal or 45° trace segment.
function Pcb.AddTrace(d, layer: string, x1: number, y1: number, x2: number, y2: number)
	if layer ~= "T" and layer ~= "B" then return false, "Bad layer" end
	if layer == "B" and d.layers < 2 then return false, "Enable the bottom layer first" end
	if #d.segs >= Pcb.MaxSegments then return false, "Too many trace segments" end
	local dx, dy = x2 - x1, y2 - y1
	if dx == 0 and dy == 0 then return false, "Zero-length trace" end
	if dx ~= 0 and dy ~= 0 and math.abs(dx) ~= math.abs(dy) then return false, "Traces run at 0°, 45° or 90°" end
	for _, v in ipairs({ x1, y1, x2, y2 }) do
		if v ~= math.floor(v) then return false, "Traces snap to the grid" end
	end
	if math.min(x1, x2) < 0 or math.min(y1, y2) < 0 or math.max(x1, x2) >= d.w or math.max(y1, y2) >= d.h then return false, "Trace leaves the board" end
	table.insert(d.segs, { layer, x1, y1, x2, y2 })
	d.manufactured = false
	return true
end

function Pcb.AddVia(d, x: number, y: number)
	if d.layers < 2 then return false, "Vias need a two-layer board" end
	if #d.vias >= Pcb.MaxVias then return false, "Too many vias" end
	table.insert(d.vias, { x, y })
	d.manufactured = false
	return true
end

function Pcb.RemoveAt(d, x: number, y: number, layer: string)
	for i = #d.segs, 1, -1 do
		local s = d.segs[i]
		if s[1] == layer then
			local steps = math.max(math.abs(s[4] - s[2]), math.abs(s[5] - s[3]))
			for k = 0, steps do
				local cx = s[2] + (steps == 0 and 0 or (s[4] - s[2]) * k / steps)
				local cy = s[3] + (steps == 0 and 0 or (s[5] - s[3]) * k / steps)
				if cx == x and cy == y then
					table.remove(d.segs, i)
					d.manufactured = false
					return true
				end
			end
		end
	end
	for i = #d.vias, 1, -1 do
		if d.vias[i][1] == x and d.vias[i][2] == y then
			table.remove(d.vias, i)
			return true
		end
	end
	return false
end

-- Rasterise copper into cells: cells[layer][key] = { kind, id }
local function raster(d)
	local cells = { T = {}, B = {} }
	local pads = {}
	for ref, p in pairs(d.parts) do
		if p.placed then
			for i, pos in ipairs(Pcb.PadPositions(p)) do
				local key = pos.x .. "," .. pos.y
				local id = "pad:" .. ref .. "." .. i
				pads[ref .. "." .. i] = pos
				for _, l in ipairs({ "T", "B" }) do
					cells[l][key] = cells[l][key] or {}
					table.insert(cells[l][key], id)
				end
			end
		end
	end
	for si, s in ipairs(d.segs) do
		local steps = math.max(math.abs(s[4] - s[2]), math.abs(s[5] - s[3]))
		for k = 0, steps do
			local cx = s[2] + (s[4] - s[2]) * k / steps
			local cy = s[3] + (s[5] - s[3]) * k / steps
			local key = cx .. "," .. cy
			cells[s[1]][key] = cells[s[1]][key] or {}
			table.insert(cells[s[1]][key], "seg:" .. si)
		end
	end
	for vi, v in ipairs(d.vias) do
		local key = v[1] .. "," .. v[2]
		for _, l in ipairs({ "T", "B" }) do
			cells[l][key] = cells[l][key] or {}
			table.insert(cells[l][key], "via:" .. vi)
		end
	end
	return cells, pads
end

-- Full analysis: connectivity islands, DRC, unrouted connections.
function Pcb.Analyze(d)
	local cells, pads = raster(d)
	-- union-find over copper objects; objects in the same cell (same layer) touch
	local parent = {}
	local function find(x)
		if parent[x] == nil then parent[x] = x end
		if parent[x] ~= x then parent[x] = find(parent[x]) end
		return parent[x]
	end
	local function union(a, b)
		parent[find(a)] = find(b)
	end
	for _, layer in pairs(cells) do
		for _, objs in pairs(layer) do
			for i = 2, #objs do
				union(objs[1], objs[i])
			end
			find(objs[1])
		end
	end
	-- netOf pad
	local padNet = {}
	for name, pins in pairs(d.nets) do
		for _, pin in ipairs(pins) do
			padNet[pin] = name
		end
	end
	local errors, warnings = {}, {}
	-- islands -> set of nets
	local islandNets = {}
	for pin in pairs(pads) do
		local root = find("pad:" .. pin)
		islandNets[root] = islandNets[root] or {}
		local net = padNet[pin] or ("(unconnected " .. pin .. ")")
		islandNets[root][net] = true
	end
	for _, nets in pairs(islandNets) do
		local names = {}
		for n in pairs(nets) do
			if not string.find(n, "^%(") then table.insert(names, n) end
		end
		if #names > 1 then
			table.sort(names)
			table.insert(errors, { kind = "short", text = "Short circuit between nets " .. table.concat(names, " and ") })
		end
	end
	-- clearance: adjacent cells on a layer carrying different islands that map to different nets
	local function islandNet(obj)
		local nets = islandNets[find(obj)]
		if not nets then return nil end
		for n in pairs(nets) do
			return n
		end
		return nil
	end
	local clearance = 0
	for l, layer in pairs(cells) do
		for key, objs in pairs(layer) do
			local x, y = string.match(key, "^(%-?%d+),(%-?%d+)$")
			x, y = tonumber(x), tonumber(y)
			for _, off in ipairs({ { 1, 0 }, { 0, 1 } }) do
				local other = layer[(x + off[1]) .. "," .. (y + off[2])]
				local function hasPad(list)
					for _, o in ipairs(list) do
						if string.sub(o, 1, 4) == "pad:" then return true end
					end
					return false
				end
				-- pad-to-pad spacing is fixed by the footprint (0.1" pitch is legal, and a trace ending in a pad
				-- is part of that pad); only copper drawn between pads is clearance-checked
				if other and not (hasPad(objs) and hasPad(other)) then
					local a, b = find(objs[1]), find(other[1])
					if a ~= b then
						local na, nb = islandNet(objs[1]), islandNet(other[1])
						if na and nb and na ~= nb then
							clearance += 1
							if clearance <= 8 then
								table.insert(errors, {
									kind = "clearance",
									x = x,
									y = y,
									layer = l,
									text = string.format("Clearance: %s and %s are too close at (%d, %d) on %s", na, nb, x, y, l == "T" and "top" or "bottom"),
								})
							end
						end
					end
				end
			end
		end
	end
	-- unrouted: pins of a net that are not in the same island
	local unrouted = 0
	local unroutedList = {}
	for name, pins in pairs(d.nets) do
		local roots = {}
		for _, pin in ipairs(pins) do
			if pads[pin] then
				local r = find("pad:" .. pin)
				roots[r] = true
			else
				unrouted += 1
				table.insert(unroutedList, name .. ": " .. pin .. " (part not placed)")
			end
		end
		local count = 0
		for _ in pairs(roots) do
			count += 1
		end
		if count > 1 then
			unrouted += count - 1
			table.insert(unroutedList, name .. ": " .. (count - 1) .. " connection(s) missing")
		end
	end
	-- footprint overlap and off-board
	local placed = {}
	for _, p in pairs(d.parts) do
		if p.placed then
			table.insert(placed, p)
		else
			table.insert(warnings, p.ref .. " is not placed on the board")
		end
	end
	for i = 1, #placed do
		for j = i + 1, #placed do
			local a, b = Pcb.PadPositions(placed[i]), Pcb.PadPositions(placed[j])
			for _, pa in ipairs(a) do
				for _, pb in ipairs(b) do
					if pa.x == pb.x and pa.y == pb.y then table.insert(errors, { kind = "overlap", text = placed[i].ref .. " overlaps " .. placed[j].ref }) end
				end
			end
		end
	end
	return {
		errors = errors,
		warnings = warnings,
		unrouted = unrouted,
		unroutedList = unroutedList,
		drcErrors = #errors,
		layers = d.layers,
		segments = #d.segs,
		vias = #d.vias,
	}
end

-- Manufacturing: cost and yield depend on area, layers, holes and how dense the routing is.
function Pcb.Manufacture(d, material: string?)
	local a = Pcb.Analyze(d)
	if a.drcErrors > 0 then return false, "Fix " .. a.drcErrors .. " DRC error(s) before manufacturing" end
	if a.unrouted > 0 then return false, "Route all connections before manufacturing" end
	local holes = 0
	for _, p in pairs(d.parts) do
		holes += #Pcb.Footprints[p.fp].pads
	end
	holes += #d.vias
	local areaIn2 = (d.w * 0.1) * (d.h * 0.1)
	local mat = material == "aluminium" and 1.6 or (material == "flex" and 2.2 or 1)
	local cost = math.ceil((4 + areaIn2 * 1.5 * mat + d.layers * 6 + holes * 0.15) * 10) / 10
	local density = (#d.segs + #d.vias * 2) / math.max(1, d.w * d.h)
	local yield = math.clamp(0.99 - density * 0.6 - (d.layers - 1) * 0.02, 0.8, 0.99)
	d.manufactured = true
	return true,
		{
			cost = cost,
			yield = math.floor(yield * 100),
			holes = holes,
			area = areaIn2,
			material = material or "FR-4",
			note = "Simplified fabrication model: cost and yield are game estimates.",
		}
end

-- Parts list for the soldering station (pads become joints).
function Pcb.ToSolderParts(d)
	local out = {}
	local minX, minY = math.huge, math.huge
	for _, p in pairs(d.parts) do
		if p.placed then
			for _, pos in ipairs(Pcb.PadPositions(p)) do
				minX, minY = math.min(minX, pos.x), math.min(minY, pos.y)
			end
		end
	end
	for _, p in pairs(d.parts) do
		if p.placed then
			local pins = {}
			for i, pos in ipairs(Pcb.PadPositions(p)) do
				pins[i] = { pos.x - minX + 2, pos.y - minY + 2 }
			end
			table.insert(out, { id = p.ref, type = p.fp, label = p.value, polar = p.fp == "led" or p.fp == "dip8", pins = pins })
		end
	end
	return out
end

function Pcb.Serialize(d)
	local parts = {}
	for _, p in pairs(d.parts) do
		table.insert(parts, { p.ref, p.fp, p.value, p.x, p.y, p.rot, p.placed })
	end
	local nets = {}
	for name, pins in pairs(d.nets) do
		nets[name] = table.clone(pins)
	end
	return { v = 1, t = d.template, w = d.w, h = d.h, l = d.layers, p = parts, n = nets, s = d.segs, vi = d.vias, m = d.manufactured }
end

function Pcb.Deserialize(data)
	if typeof(data) ~= "table" then return Pcb.New() end
	local d = Pcb.New(typeof(data.t) == "string" and Pcb.Templates[data.t] and data.t or nil)
	d.w = math.clamp(tonumber(data.w) or d.w, 8, 40)
	d.h = math.clamp(tonumber(data.h) or d.h, 8, 30)
	d.layers = (data.l == 2) and 2 or 1
	if not d.template then
		d.parts = {}
		d.nets = {}
	end
	for i, row in ipairs(typeof(data.p) == "table" and data.p or {}) do
		if i > Pcb.MaxParts then break end
		if typeof(row) == "table" and typeof(row[1]) == "string" and typeof(row[2]) == "string" then
			if not d.parts[row[1]] then Pcb.AddPart(d, row[1], row[2], tostring(row[3] or "")) end
			if d.parts[row[1]] and row[7] then Pcb.PlacePart(d, row[1], tonumber(row[4]) or 0, tonumber(row[5]) or 0, tonumber(row[6]) or 0) end
		end
	end
	if not d.template and typeof(data.n) == "table" then
		for name, pins in pairs(data.n) do
			if typeof(name) == "string" and typeof(pins) == "table" then
				for _, pin in ipairs(pins) do
					if typeof(pin) == "string" then Pcb.Connect(d, name, pin) end
				end
			end
		end
	end
	for i, s in ipairs(typeof(data.s) == "table" and data.s or {}) do
		if i > Pcb.MaxSegments then break end
		if typeof(s) == "table" then Pcb.AddTrace(d, s[1], tonumber(s[2]) or -1, tonumber(s[3]) or -1, tonumber(s[4]) or -1, tonumber(s[5]) or -1) end
	end
	for i, v in ipairs(typeof(data.vi) == "table" and data.vi or {}) do
		if i > Pcb.MaxVias then break end
		if typeof(v) == "table" then Pcb.AddVia(d, tonumber(v[1]) or 0, tonumber(v[2]) or 0) end
	end
	d.manufactured = data.m == true
	return d
end

return Pcb
