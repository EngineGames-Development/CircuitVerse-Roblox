-- CircuitVerse CircuitModel
-- The authoritative data model of a breadboard circuit: component placements, wires and the
-- breadboard's internal strip connectivity. Pure data + pure functions, shared by server and client.
-- The visual wire system is only a rendering of exactly this graph.
--
-- Point keys:
--   "x,y"              breadboard hole (x = 1..Columns, y = 0..13, see Config.Breadboard)
--   "<compId>:<pin>"   pin on an off-board device (MCU board, Pi, FPGA)
--   "PSU:+" "PSU:-"    bench power supply terminals (PSU:- is the bench ground)
--   "GEN:OUT" "GEN:GND" bench function generator

local Shared = script.Parent.Parent.Shared
local Config = require(Shared.Config)
local Registry = require(Shared.ComponentRegistry)

local Model = {}
local COLS = Config.Breadboard.Columns
local ROWS = Config.Breadboard.Rows

Model.BenchPoints = { "PSU:+", "PSU:-", "GEN:OUT", "GEN:GND" }
local benchSet = {}
for _, p in ipairs(Model.BenchPoints) do
	benchSet[p] = true
end

export type Comp = { id: string, type: string, x: number, y: number, rot: number, props: { [string]: any } }
export type Wire = { id: string, a: string, b: string, color: number }
export type Circuit = {
	v: number,
	nextId: number,
	comps: { [string]: Comp },
	wires: { [string]: Wire },
	bench: { [string]: any },
}

function Model.New(): Circuit
	return {
		v = 1,
		nextId = 1,
		comps = {},
		wires = {},
		bench = {
			psuVoltage = 5,
			psuCurrentLimit = 1,
			psuOn = true,
			genOn = false,
			genWave = "square",
			genFreq = 1,
			genAmp = 5,
			genOffset = 0,
		},
	}
end

function Model.HoleKey(x: number, y: number): string
	return x .. "," .. y
end

function Model.ParseHole(key: string): (number?, number?)
	local x, y = string.match(key, "^(%d+),(%d+)$")
	if not x then
		return nil, nil
	end
	return tonumber(x), tonumber(y)
end

function Model.InBounds(x: number, y: number): boolean
	return x >= 1 and x <= COLS and y >= 0 and y < ROWS
end

-- Internal breadboard connectivity: which conductive strip does this hole belong to?
function Model.StripOf(x: number, y: number): string
	if y == 0 then return "rail:TN" end
	if y == 1 then return "rail:TP" end
	if y == 12 then return "rail:BP" end
	if y == 13 then return "rail:BN" end
	if y >= 2 and y <= 6 then
		return "col:" .. x .. ":top"
	end
	return "col:" .. x .. ":bot"
end

function Model.RowName(y: number): string
	return Config.Breadboard.RowLabels[y] or "?"
end

function Model.DescribePoint(key: string, circuit: Circuit?): string
	local x, y = Model.ParseHole(key)
	if x and y then
		if y <= 1 or y >= 12 then
			return ((y == 1 or y == 12) and "+ rail " or "− rail ") .. ((y <= 1) and "(top) " or "(bottom) ") .. x
		end
		return string.upper(Model.RowName(y)) .. x
	end
	local cid, pin = string.match(key, "^(.-):(.+)$")
	if cid and circuit and circuit.comps[cid] then
		local def = Registry.Get(circuit.comps[cid].type)
		return (def and def.name or cid) .. " " .. pin
	end
	return key
end

local function rotate(dx: number, dy: number, rot: number): (number, number)
	rot = rot % 4
	if rot == 0 then return dx, dy end
	if rot == 1 then return -dy, dx end
	if rot == 2 then return -dx, -dy end
	return dy, -dx
end
Model.Rotate = rotate

-- Returns { {pin = name, key = pointKey, x = , y = } ... } for a component instance.
function Model.PinPoints(comp: Comp)
	local def = Registry.Get(comp.type)
	local out = {}
	if not def then
		return out
	end
	if def.offboard then
		for _, p in ipairs(def.pins) do
			table.insert(out, { pin = p.name, key = comp.id .. ":" .. p.name })
		end
		return out
	end
	for _, p in ipairs(def.pins) do
		local dx, dy = rotate(p.dx, p.dy, comp.rot or 0)
		local x, y = comp.x + dx, comp.y + dy
		table.insert(out, { pin = p.name, key = Model.HoleKey(x, y), x = x, y = y })
	end
	return out
end

function Model.IsValidPoint(circuit: Circuit, key: string): boolean
	if typeof(key) ~= "string" or #key > 40 then return false end
	if benchSet[key] then return true end
	local x, y = Model.ParseHole(key)
	if x and y then
		return Model.InBounds(x, y)
	end
	local cid, pin = string.match(key, "^(.-):(.+)$")
	if not cid then return false end
	local comp = circuit.comps[cid]
	if not comp then return false end
	local def = Registry.Get(comp.type)
	if not def or not def.offboard then return false end
	return Registry.PinIndex(def, pin) ~= nil
end

-- Occupancy map: hole key -> {kind = "pin"|"wire", id = ...}. One lead per hole, like the real thing.
function Model.Occupancy(circuit: Circuit, ignoreComp: string?, ignoreWire: string?)
	local occ = {}
	for id, c in pairs(circuit.comps) do
		if id ~= ignoreComp then
			for _, pp in ipairs(Model.PinPoints(c)) do
				if pp.x then
					occ[pp.key] = { kind = "pin", id = id, pin = pp.pin }
				end
			end
		end
	end
	for id, w in pairs(circuit.wires) do
		if id ~= ignoreWire then
			if Model.ParseHole(w.a) then occ[w.a] = { kind = "wire", id = id } end
			if Model.ParseHole(w.b) then occ[w.b] = { kind = "wire", id = id } end
		end
	end
	return occ
end

local function count(t): number
	local n = 0
	for _ in pairs(t) do
		n += 1
	end
	return n
end
Model.Count = count

function Model.ValidatePlacement(circuit: Circuit, typeId: string, x: number, y: number, rot: number, ignoreComp: string?): (boolean, string?)
	local def = Registry.Get(typeId)
	if not def then return false, "Unknown component" end
	if def.offboard then
		for _, c in pairs(circuit.comps) do
			if c.id ~= ignoreComp and Registry.Get(c.type).offboard then
				return false, "This bench already has a computing board. Remove it first"
			end
		end
		return true, nil
	end
	if typeof(x) ~= "number" or typeof(y) ~= "number" or x ~= math.floor(x) or y ~= math.floor(y) then
		return false, "Invalid position"
	end
	if rot ~= 0 and rot ~= 1 and rot ~= 2 and rot ~= 3 then
		return false, "Invalid rotation"
	end
	if def.straddle then
		if rot ~= 0 and rot ~= 2 then
			return false, def.name .. " must sit horizontally across the centre channel"
		end
		if (rot == 0 and y ~= 6) or (rot == 2 and y ~= 7) then
			return false, def.name .. " must straddle the centre channel (rows e/f)"
		end
	end
	local occ = Model.Occupancy(circuit, ignoreComp)
	local probe = { id = "?", type = typeId, x = x, y = y, rot = rot, props = {} }
	local seen = {}
	for _, pp in ipairs(Model.PinPoints(probe)) do
		if not Model.InBounds(pp.x, pp.y) then return false, "A lead would be off the breadboard" end
		if occ[pp.key] then return false, "Hole " .. Model.DescribePoint(pp.key) .. " is already used" end
		if seen[pp.key] then return false, "Overlapping leads" end
		seen[pp.key] = true
	end
	return true, nil
end

local function newId(circuit: Circuit, prefix: string): string
	local id = prefix .. circuit.nextId
	circuit.nextId += 1
	return id
end

function Model.AddComponent(circuit: Circuit, typeId: string, x: number, y: number, rot: number?, props: { [string]: any }?): (Comp?, string?)
	if count(circuit.comps) >= Config.Limits.MaxComponentsPerCircuit then
		return nil, "Component limit reached"
	end
	local def = Registry.Get(typeId)
	if not def then return nil, "Unknown component" end
	local r = rot or 0
	if def.offboard then
		x, y, r = 0, 0, 0
	end
	local ok, err = Model.ValidatePlacement(circuit, typeId, x, y, r)
	if not ok then return nil, err end
	local comp: Comp = { id = newId(circuit, "c"), type = typeId, x = x, y = y, rot = r, props = table.clone(def.props) }
	circuit.comps[comp.id] = comp
	if props then
		for k, v in pairs(props) do
			Model.SetProp(circuit, comp, k, v)
		end
	end
	return comp, nil
end

function Model.MoveComponent(circuit: Circuit, id: string, x: number, y: number, rot: number): (boolean, string?)
	local comp = circuit.comps[id]
	if not comp then return false, "No such component" end
	local ok, err = Model.ValidatePlacement(circuit, comp.type, x, y, rot, id)
	if not ok then return false, err end
	comp.x, comp.y, comp.rot = x, y, rot
	return true, nil
end

function Model.RemoveComponent(circuit: Circuit, id: string): boolean
	if not circuit.comps[id] then return false end
	circuit.comps[id] = nil
	-- drop wires that ended on this board's pins
	local prefix = id .. ":"
	for wid, w in pairs(circuit.wires) do
		if string.sub(w.a, 1, #prefix) == prefix or string.sub(w.b, 1, #prefix) == prefix then
			circuit.wires[wid] = nil
		end
	end
	return true
end

function Model.AddWire(circuit: Circuit, a: string, b: string, color: any): (Wire?, string?)
	if count(circuit.wires) >= Config.Limits.MaxWiresPerCircuit then return nil, "Wire limit reached" end
	if a == b then return nil, "A wire needs two different ends" end
	if not Model.IsValidPoint(circuit, a) or not Model.IsValidPoint(circuit, b) then
		return nil, "Invalid wire endpoint"
	end
	local occ = Model.Occupancy(circuit)
	if Model.ParseHole(a) and occ[a] then return nil, "Hole " .. Model.DescribePoint(a) .. " is already used" end
	if Model.ParseHole(b) and occ[b] then return nil, "Hole " .. Model.DescribePoint(b) .. " is already used" end
	local c = tonumber(color) or 1
	if c < 1 or c > #Config.WireColors then c = 1 end
	local w: Wire = { id = newId(circuit, "w"), a = a, b = b, color = math.floor(c) }
	circuit.wires[w.id] = w
	return w, nil
end

function Model.RemoveWire(circuit: Circuit, id: string): boolean
	if circuit.wires[id] then
		circuit.wires[id] = nil
		return true
	end
	return false
end

-- Props are validated against the definition: only keys that exist in the def, same type,
-- numbers clamped to sane ranges or snapped to the option list.
local numericRanges = {
	resistance = { 0.1, 1e7 }, capacitance = { 1e-12, 0.01 }, inductance = { 1e-6, 10 }, position = { 0, 1 },
	rating = { 0.01, 10 }, light = { 0, 1 }, temperature = { -40, 150 }, distance = { 2, 400 }, voltage = { 0, 30 },
	ratio = { 0.01, 10 }, humidity = { 0, 100 }, pressure = { 300, 1100 }, ax = { -4, 4 }, ay = { -4, 4 }, az = { -4, 4 },
	gx = { -500, 500 }, gy = { -500, 500 }, gz = { -500, 500 },
}
-- Only these props may be changed by players; the rest (vf, beta, ...) are part of the part's identity.
local editable = {
	resistance = true, capacitance = true, position = true, rating = true, light = true, temperature = true,
	distance = true, voltage = true, ratio = true, humidity = true, pressure = true, pressed = true, magnet = true,
	motion = true, ax = true, ay = true, az = true, gx = true, gy = true, gz = true,
}
function Model.SetProp(circuit: Circuit, comp: Comp, key: string, value: any): (boolean, string?)
	local def = Registry.Get(comp.type)
	if not def or def.props[key] == nil or not editable[key] then return false, "Property is not editable" end
	local default = def.props[key]
	if typeof(value) ~= typeof(default) then return false, "Wrong type" end
	if typeof(value) == "number" then
		if value ~= value or value == math.huge or value == -math.huge then return false, "Invalid number" end
		local opts = def.propOptions and def.propOptions[key]
		if opts then
			local snapped = nil
			for _, o in ipairs(opts) do
				if math.abs(o - value) <= math.abs(o) * 1e-6 then snapped = o end
			end
			if not snapped then return false, "Value not available" end
			value = snapped
		else
			local r = numericRanges[key]
			if r then value = math.clamp(value, r[1], r[2]) end
		end
	end
	comp.props[key] = value
	return true, nil
end

-- Union-find over all points. Result:
-- { netOf = fn(pointKey) -> netIndex?, nets = { {root, pins = { {comp, pin} }, strips} }, pinNet = [compId][pin] = netIndex, count }
function Model.BuildNets(circuit: Circuit)
	local parent: { [string]: string } = {}
	local function find(k: string): string
		local p = parent[k]
		if p == nil then
			parent[k] = k
			return k
		end
		if p == k then return k end
		local r = find(p)
		parent[k] = r
		return r
	end
	local function union(a: string, b: string)
		local ra, rb = find(a), find(b)
		if ra ~= rb then parent[ra] = rb end
	end
	local function canon(key: string): string
		local x, y = Model.ParseHole(key)
		if x and y then return Model.StripOf(x, y) end
		return key
	end
	for _, w in pairs(circuit.wires) do
		union(canon(w.a), canon(w.b))
	end
	local pinNet = {}
	for id, c in pairs(circuit.comps) do
		pinNet[id] = {}
		for _, pp in ipairs(Model.PinPoints(c)) do
			pinNet[id][pp.pin] = canon(pp.key)
			find(canon(pp.key))
		end
	end
	for _, k in ipairs(Model.BenchPoints) do
		find(k)
	end
	local index = {}
	local nets = {}
	local function netIndex(root: string): number
		local i = index[root]
		if not i then
			table.insert(nets, { root = root, pins = {}, strips = {} })
			i = #nets
			index[root] = i
		end
		return i
	end
	for k in pairs(parent) do
		local i = netIndex(find(k))
		table.insert(nets[i].strips, k)
	end
	local resolved = {}
	for id, pins in pairs(pinNet) do
		resolved[id] = {}
		for pin, key in pairs(pins) do
			local i = netIndex(find(key))
			resolved[id][pin] = i
			table.insert(nets[i].pins, { comp = id, pin = pin })
		end
	end
	local function netOf(pointKey: string): number?
		local k = canon(pointKey)
		if parent[k] == nil then return nil end
		return index[find(k)]
	end
	return { nets = nets, pinNet = resolved, netOf = netOf, count = #nets }
end

-- Static (pre-simulation) diagnostics: dangling leads and leads shorted by the same strip.
function Model.StaticDiagnostics(circuit: Circuit, netInfo)
	netInfo = netInfo or Model.BuildNets(circuit)
	local out = {}
	local wireTouch = {}
	for _, w in pairs(circuit.wires) do
		local na, nb = netInfo.netOf(w.a), netInfo.netOf(w.b)
		if na then wireTouch[na] = (wireTouch[na] or 0) + 1 end
		if nb then wireTouch[nb] = (wireTouch[nb] or 0) + 1 end
	end
	local benchNets = {}
	for _, k in ipairs(Model.BenchPoints) do
		local n = netInfo.netOf(k)
		if n then benchNets[n] = true end
	end
	for id, c in pairs(circuit.comps) do
		local def = Registry.Get(c.type)
		if def and not def.offboard then
			for pin, n in pairs(netInfo.pinNet[id]) do
				local net = netInfo.nets[n]
				if #net.pins <= 1 and not wireTouch[n] and not benchNets[n] then
					table.insert(out, { level = "warn", comp = id, text = def.name .. " pin " .. pin .. " is not connected to anything" })
				end
			end
			local pins = netInfo.pinNet[id]
			for a, na in pairs(pins) do
				for b, nb in pairs(pins) do
					local bothCom = string.sub(a, 1, 3) == "COM" and string.sub(b, 1, 3) == "COM"
					if a < b and na == nb and def.sim ~= "button" and not bothCom then
						table.insert(out, { level = "warn", comp = id, text = def.name .. ": pins " .. a .. " and " .. b .. " are shorted together (same strip?)" })
					end
				end
			end
		end
	end
	return out
end

----------------------------------------------------------------- serialization
-- Projects are stored as plain, validated tables (never Instances).
function Model.Serialize(circuit: Circuit)
	local comps = {}
	for _, c in pairs(circuit.comps) do
		table.insert(comps, { c.id, c.type, c.x, c.y, c.rot, c.props })
	end
	table.sort(comps, function(a, b) return tonumber(string.sub(a[1], 2)) < tonumber(string.sub(b[1], 2)) end)
	local wires = {}
	for _, w in pairs(circuit.wires) do
		table.insert(wires, { w.id, w.a, w.b, w.color })
	end
	return { v = 1, c = comps, w = wires, b = table.clone(circuit.bench) }
end

-- Rebuilds a circuit from untrusted data, re-validating every placement, prop and wire.
function Model.Deserialize(data: any): (Circuit, { string })
	local circuit = Model.New()
	local problems = {}
	if typeof(data) ~= "table" then
		return circuit, { "Project data was not a table" }
	end
	local idMap = {}
	if typeof(data.c) == "table" then
		for i, entry in ipairs(data.c) do
			if i > Config.Limits.MaxComponentsPerCircuit then break end
			if typeof(entry) == "table" and typeof(entry[2]) == "string" and Registry.Get(entry[2]) then
				local comp, err = Model.AddComponent(circuit, entry[2], tonumber(entry[3]) or 0, tonumber(entry[4]) or 0, tonumber(entry[5]) or 0, nil)
				if comp then
					if typeof(entry[6]) == "table" then
						for k, v in pairs(entry[6]) do
							if typeof(k) == "string" then Model.SetProp(circuit, comp, k, v) end
						end
					end
					-- keep the original id when it is well-formed and free, so server and clients agree on ids
					local orig = entry[1]
					local num = typeof(orig) == "string" and tonumber(string.match(orig, "^c(%d+)$"))
					if num and num < 1e6 and not circuit.comps[orig] then
						circuit.comps[comp.id] = nil
						comp.id = orig
						circuit.comps[orig] = comp
						circuit.nextId = math.max(circuit.nextId, num + 1)
					end
					if typeof(orig) == "string" then idMap[orig] = comp.id end
				else
					table.insert(problems, "Skipped component: " .. tostring(err))
				end
			end
		end
	end
	local function remap(key: any): string?
		if typeof(key) ~= "string" or #key > 40 then return nil end
		local cid, pin = string.match(key, "^(c%d+):(.+)$")
		if cid then
			if not idMap[cid] then return nil end
			return idMap[cid] .. ":" .. pin
		end
		return key
	end
	if typeof(data.w) == "table" then
		for i, entry in ipairs(data.w) do
			if i > Config.Limits.MaxWiresPerCircuit then break end
			if typeof(entry) == "table" then
				local a, b = remap(entry[2]), remap(entry[3])
				if a and b then
					local w, err = Model.AddWire(circuit, a, b, entry[4])
					if not w then
						table.insert(problems, "Skipped wire: " .. tostring(err))
					else
						local num = typeof(entry[1]) == "string" and tonumber(string.match(entry[1], "^w(%d+)$"))
						if num and num < 1e6 and not circuit.wires[entry[1]] then
							circuit.wires[w.id] = nil
							w.id = entry[1]
							circuit.wires[w.id] = w
							circuit.nextId = math.max(circuit.nextId, num + 1)
						end
					end
				end
			end
		end
	end
	if typeof(data.b) == "table" then
		Model.SetBench(circuit, data.b)
	end
	return circuit, problems
end

local function num(v: any, lo: number, hi: number): number?
	if typeof(v) ~= "number" or v ~= v then return nil end
	return math.clamp(v, lo, hi)
end

function Model.SetBench(circuit: Circuit, b: { [string]: any })
	local bench = circuit.bench
	bench.psuVoltage = num(b.psuVoltage, 0, 30) or bench.psuVoltage
	bench.psuCurrentLimit = num(b.psuCurrentLimit, 0.001, 3) or bench.psuCurrentLimit
	bench.genFreq = num(b.genFreq, 0.1, 50) or bench.genFreq
	bench.genAmp = num(b.genAmp, 0, 10) or bench.genAmp
	bench.genOffset = num(b.genOffset, -5, 5) or bench.genOffset
	if typeof(b.psuOn) == "boolean" then bench.psuOn = b.psuOn end
	if typeof(b.genOn) == "boolean" then bench.genOn = b.genOn end
	if b.genWave == "square" or b.genWave == "sine" or b.genWave == "triangle" then bench.genWave = b.genWave end
end

function Model.Clone(circuit: Circuit): Circuit
	return (Model.Deserialize(Model.Serialize(circuit)))
end

return Model
