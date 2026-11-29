-- CircuitVerse SolderModel: through-hole assembly and soldering simulation.
-- Joint quality depends on heat time (scaled by tip temperature), solder fed, tip cleanliness and
-- neighbouring joints (bridges). The SERVER owns the clock: clients only report start/stop/feed
-- events, so timing cannot be faked. Joint states: unfinished, completed, acceptable,
-- needs_inspection, failed.
local Solder = {}

-- Board templates. Parts list pins with (x, y) pad positions in 0.1" grid units on a 24×16 board.
-- `polar` parts must be rotated correctly (rot = 0); `defects` pre-seed repair boards.
Solder.Templates = {
	led_practice = {
		name = "LED Practice Board",
		w = 24,
		h = 16,
		parts = {
			{ id = "R1", type = "resistor", label = "220Ω", pins = { { 4, 6 }, { 10, 6 } } },
			{ id = "D1", type = "led_red", label = "LED", polar = true, pins = { { 14, 6 }, { 16, 6 } } },
			{ id = "J1", type = "header", label = "PWR", pins = { { 4, 11 }, { 6, 11 } } },
		},
		nets = { { "J1.1", "R1.1" }, { "R1.2", "D1.1" }, { "D1.2", "J1.2" } },
	},
	timer_kit = {
		name = "555 Timer Kit",
		w = 24,
		h = 16,
		parts = {
			{
				id = "U1",
				type = "timer_555",
				label = "NE555",
				polar = true,
				pins = { { 8, 5 }, { 9, 5 }, { 10, 5 }, { 11, 5 }, { 11, 9 }, { 10, 9 }, { 9, 9 }, { 8, 9 } },
			},
			{ id = "R1", type = "resistor", label = "10k", pins = { { 14, 4 }, { 19, 4 } } },
			{ id = "R2", type = "resistor", label = "47k", pins = { { 14, 7 }, { 19, 7 } } },
			{ id = "C1", type = "capacitor_elec", label = "10µF", polar = true, pins = { { 15, 11 }, { 17, 11 } } },
			{ id = "D1", type = "led_red", label = "LED", polar = true, pins = { { 4, 6 }, { 6, 6 } } },
			{ id = "R3", type = "resistor", label = "470Ω", pins = { { 2, 10 }, { 7, 10 } } },
			{ id = "J1", type = "header", label = "5V", pins = { { 3, 14 }, { 5, 14 } } },
		},
		nets = {},
	},
	repair_alarm = {
		name = "Alarm Board (customer return)",
		w = 24,
		h = 16,
		prebuilt = true,
		parts = {
			{
				id = "U1",
				type = "timer_555",
				label = "NE555",
				polar = true,
				pins = { { 8, 5 }, { 9, 5 }, { 10, 5 }, { 11, 5 }, { 11, 9 }, { 10, 9 }, { 9, 9 }, { 8, 9 } },
			},
			{ id = "R1", type = "resistor", label = "1k", pins = { { 14, 4 }, { 19, 4 } } },
			{ id = "Q1", type = "npn", label = "2N3904", pins = { { 4, 4 }, { 5, 4 }, { 6, 4 } } },
			{ id = "BZ1", type = "buzzer", label = "BUZ", polar = true, pins = { { 15, 11 }, { 18, 11 } } },
			{ id = "J1", type = "header", label = "9V", pins = { { 3, 14 }, { 5, 14 } } },
		},
		-- joint index (part.pinIndex) -> defect injected at load time
		defects = { ["U1.3"] = "cold", ["R1.2"] = "cold", ["Q1.2"] = "bridge" },
		nets = {},
	},
}

Solder.Params = {
	idealHeat = { 0.9, 2.6 }, -- seconds at 350 °C
	idealSolder = { 1.0, 1.75 }, -- units fed (each feed = 0.25)
	feedStep = 0.25,
	maxFeed = 3,
	dirtPerJoint = 0.08,
	assistScale = 1.6,
}

function Solder.NewSession(templateId: string, assist: boolean?, pcbParts)
	local tpl = Solder.Templates[templateId]
	if not tpl and not pcbParts then return nil, "Unknown board" end
	local parts = pcbParts or tpl.parts
	local s = {
		template = templateId,
		name = tpl and tpl.name or "Custom PCB",
		w = tpl and tpl.w or 30,
		h = tpl and tpl.h or 20,
		parts = {},
		joints = {},
		order = {},
		tipTemp = 350,
		tipDirt = 0,
		assist = assist == true,
		done = false,
		tested = false,
		quality = 0,
		log = {},
	}
	for _, p in ipairs(parts) do
		local placed = tpl and tpl.prebuilt or false
		s.parts[p.id] = { id = p.id, type = p.type, label = p.label, polar = p.polar, placed = placed, rot = 0, pins = p.pins }
		for i, pin in ipairs(p.pins) do
			local jid = p.id .. "." .. i
			s.joints[jid] = { id = jid, part = p.id, pin = i, x = pin[1], y = pin[2], state = "unfinished", solder = 0, heat = 0, quality = 0 }
			table.insert(s.order, jid)
			if tpl and tpl.prebuilt then
				local j = s.joints[jid]
				j.state, j.solder, j.heat, j.quality = "completed", 1.25, 1.5, 88
				local defect = tpl.defects and tpl.defects[jid]
				if defect == "cold" then
					j.quality, j.defect, j.state = 38, "cold joint (dull, grainy)", "needs_inspection"
				elseif defect == "bridge" then
					j.quality, j.defect, j.state = 5, "solder bridge to neighbour", "failed"
				end
			end
		end
	end
	return s
end

local function neighbours(s, j)
	local out = {}
	for _, o in pairs(s.joints) do
		if o ~= j and math.abs(o.x - j.x) + math.abs(o.y - j.y) == 1 then table.insert(out, o) end
	end
	return out
end

-- Pure quality function (used by the server; also shown as a live preview to the client).
function Solder.Evaluate(heat: number, solder: number, temp: number, dirt: number, assist: boolean)
	local scale = assist and Solder.Params.assistScale or 1
	-- hotter tips heat the joint faster (relative to 350 °C)
	local effHeat = heat * math.clamp((temp - 200) / 150, 0.2, 2)
	local lo, hi = Solder.Params.idealHeat[1] / scale, Solder.Params.idealHeat[2] * scale
	local slo, shi = Solder.Params.idealSolder[1] / (assist and 1.3 or 1), Solder.Params.idealSolder[2] * (assist and 1.3 or 1)
	local q = 100
	local defect = nil
	if temp < 290 then
		q -= 45
		defect = "cold joint (tip too cold)"
	elseif temp > 430 then
		q -= 15
	end
	if effHeat < lo then
		q -= math.clamp((lo - effHeat) / lo, 0, 1) * 70
		defect = defect or "cold joint (not heated long enough)"
	elseif effHeat > hi then
		local over = (effHeat - hi) / hi
		q -= math.clamp(over, 0, 1.2) * 75
		if over > 0.8 then defect = "lifted pad (overheated)" end
	end
	if solder < slo then
		q -= math.clamp((slo - solder) / slo, 0, 1) * 60
		defect = defect or "insufficient solder"
	elseif solder > shi then
		q -= math.clamp((solder - shi) / shi, 0, 1) * 40
		defect = defect or "excess solder (blob)"
	end
	q -= dirt * 30
	return math.clamp(math.floor(q + 0.5), 0, 100), defect
end

local function setJointState(j)
	if j.solder <= 0 then
		j.state = "unfinished"
	elseif j.quality < 30 or j.bridge then
		j.state = "failed"
	elseif j.quality < 65 then
		j.state = "needs_inspection"
	else
		j.state = j.inspected and "acceptable" or "completed"
	end
end

-- Actions ---------------------------------------------------------------------------------------
function Solder.Place(s, partId: string, rot: number)
	local p = s.parts[partId]
	if not p then return false, "Unknown part" end
	if p.placed then return false, p.id .. " is already placed" end
	p.placed = true
	p.rot = rot % 2
	table.insert(s.log, "Placed " .. p.id .. (p.polar and p.rot ~= 0 and " (rotated)" or ""))
	return true
end

function Solder.SetTemp(s, temp: number)
	s.tipTemp = math.clamp(math.floor(temp), 200, 450)
end

function Solder.Clean(s)
	s.tipDirt = 0
end

-- heat = seconds the iron was held (measured by the server), solder = units fed during the hold
function Solder.Solder(s, jointId: string, heat: number, solder: number)
	local j = s.joints[jointId]
	if not j then return false, "Unknown joint" end
	if not s.parts[j.part].placed then return false, "Place " .. j.part .. " before soldering it" end
	if j.state ~= "unfinished" then return false, "Joint already soldered. Desolder (wick) it first to rework" end
	j.heat = heat
	j.solder = math.clamp(solder, 0, Solder.Params.maxFeed)
	if j.solder <= 0 then return false, "No solder was fed. Hold the iron and press the feed key" end
	local q, defect = Solder.Evaluate(heat, j.solder, s.tipTemp, s.tipDirt, s.assist)
	j.quality, j.defect = q, defect
	j.inspected = false
	-- excess solder next to a finished neighbour can bridge
	if j.solder > Solder.Params.idealSolder[2] * 1.25 then
		for _, o in ipairs(neighbours(s, j)) do
			if o.solder > 0 then
				j.bridge, o.bridge = true, true
				j.defect = "solder bridge to " .. o.id
				o.defect = "solder bridge to " .. j.id
				setJointState(o)
			end
		end
	end
	setJointState(j)
	s.tipDirt = math.clamp(s.tipDirt + Solder.Params.dirtPerJoint, 0, 1)
	return true, j
end

function Solder.Wick(s, jointId: string)
	local j = s.joints[jointId]
	if not j then return false, "Unknown joint" end
	if j.solder <= 0 then return false, "Nothing to remove" end
	j.solder, j.quality, j.heat, j.defect, j.inspected = 0, 0, 0, nil, false
	if j.bridge then
		j.bridge = false
		for _, o in ipairs(neighbours(s, j)) do
			if o.bridge then
				o.bridge = false
				o.defect = nil
				setJointState(o)
			end
		end
	end
	setJointState(j)
	s.tested = false
	s.done = false
	return true
end

function Solder.RemovePart(s, partId: string)
	local p = s.parts[partId]
	if not p or not p.placed then return false, "Part is not placed" end
	for _, j in pairs(s.joints) do
		if j.part == partId and j.solder > 0 then return false, "Desolder all of " .. partId .. "'s joints first" end
	end
	p.placed = false
	p.rot = 0
	return true
end

function Solder.Inspect(s)
	local found = 0
	for _, j in pairs(s.joints) do
		if j.solder > 0 then
			j.inspected = true
			if j.defect then
				found += 1
			end
			setJointState(j)
		end
	end
	return found
end

function Solder.Test(s)
	local problems = {}
	local total, n = 0, 0
	for _, p in pairs(s.parts) do
		if not p.placed then table.insert(problems, p.id .. " is missing") end
		if p.placed and p.polar and p.rot ~= 0 then table.insert(problems, p.id .. " is installed backwards") end
	end
	for _, id in ipairs(s.order) do
		local j = s.joints[id]
		if j.state == "unfinished" then
			table.insert(problems, j.id .. " is not soldered")
		elseif j.state == "failed" then
			table.insert(problems, j.id .. ": " .. (j.defect or "failed joint"))
		elseif j.quality < 50 then
			table.insert(problems, j.id .. " is intermittent (" .. (j.defect or "weak joint") .. ")")
		end
		total += j.quality
		n += 1
	end
	s.quality = n > 0 and math.floor(total / n) or 0
	s.tested = #problems == 0
	s.done = s.tested
	return s.tested, problems
end

-- Compact form sent to clients / stored for mission checks.
function Solder.Summary(s)
	return { template = s.template, done = s.done, tested = s.tested, quality = s.quality }
end

return Solder
