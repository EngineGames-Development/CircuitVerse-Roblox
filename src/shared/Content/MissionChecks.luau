-- CircuitVerse MissionChecks: verifies a player's work by SIMULATING it. Every check type below runs
-- the shared engines (CircuitSolver / BenchRunner / VeriLite / LogicGraph / OHM-8) against the
-- submitted bench state and inspects the behaviour. There are no stored "answers": any working
-- design passes. Runs on the server for rewards and on the client for live pre-checks.
local OW = script.Parent.Parent
local Registry = require(OW.Shared.ComponentRegistry)
local Model = require(OW.Simulation.CircuitModel)
local Runner = require(OW.Simulation.BenchRunner)
local VL = require(OW.Languages.VeriLite)
local HdlLib = require(OW.Languages.HdlLibrary)
local Graph = require(OW.Simulation.LogicGraph)
local Asm = require(OW.Languages.Ohm8Assembler)
local FS = require(OW.Simulation.VirtualFS)

local Checks = {}

local function compsOf(circuit, pred)
	local out = {}
	for _, c in pairs(circuit.comps) do
		local def = Registry.Get(c.type)
		if def and pred(def, c) then table.insert(out, c) end
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end
local function isLed(def)
	return def.sim == "led"
end

-- Build a runner from bench state; loads the program if the check needs it.
local function makeRunner(state, withProgram: boolean?, mutate)
	local circuit = Model.Deserialize(state.circuit)
	if mutate then mutate(circuit) end
	local r = Runner.new(circuit)
	if state.piFiles then
		r.fs = FS.Deserialize(state.piFiles)
	else
		r.fs = FS.new()
	end
	if withProgram then
		local lang = r.boardDef and (r.boardDef.mcu.fpga and "verilite" or (r.boardDef.mcu.computer and "pylite" or "clite"))
		if not lang then return nil, "Place a computing board on the bench" end
		local src = state.code and state.code[lang]
		if not src or src == "" then return nil, "Write a program first" end
		local ok, errs = r:LoadProgram(lang, src)
		if not ok then return nil, "Program does not compile: line " .. errs[1].line .. ": " .. errs[1].msg end
		r:StartProgram()
	end
	return r, circuit
end

local function run(r, seconds: number, every)
	local t = 0
	while t < seconds - 1e-9 do
		r:Tick(0.05)
		t += 0.05
		if every then every(t) end
		local status = r:ProgramStatus()
		if status == "error" then return false end
	end
	return true
end

local function programError(r)
	local status, err = r:ProgramStatus()
	if status == "error" and err then return "Program crashed at line " .. tostring(err.line) .. ": " .. tostring(err.msg) end
	return nil
end

local T = {}
Checks.Types = T

----------------------------------------------------------------- tier 0-2: circuits
T.ledLit = function(state, spec)
	local r, circuit = makeRunner(state, spec.program)
	if not r then return false, circuit end
	run(r, spec.seconds or 0.3)
	local lit = 0
	for _, c in
		ipairs(compsOf(circuit, function(def)
			return isLed(def) and (spec.types == nil or table.find(spec.types, def.id) ~= nil)
		end))
	do
		local st = r.solver:State(c.id)
		if st and st.on and not st.failed then
			if spec.current then
				if st.i >= spec.current[1] and st.i <= spec.current[2] then
					lit += 1
				end
			else
				lit += 1
			end
		end
	end
	local need = spec.min or 1
	if lit >= need then return true, string.format("%d LED(s) lit correctly", lit) end
	if spec.current then
		return false, string.format("Need %d LED(s) lit with %.0f–%.0f mA (found %d)", need, spec.current[1] * 1000, spec.current[2] * 1000, lit)
	end
	return false, string.format("Need %d lit LED(s), found %d. Check polarity and that the loop reaches ground.", need, lit)
end

T.noFailures = function(state, spec)
	local r = makeRunner(state, spec.program)
	if not r then return false, "Bench is empty" end
	run(r, spec.seconds or 1)
	for _, d in ipairs(r.solver:Diagnostics()) do
		if d.level == "bad" then return false, d.text end
	end
	return true, "Nothing burnt, blown or bulged"
end

T.uses = function(state, spec)
	local circuit = Model.Deserialize(state.circuit)
	local n = #compsOf(circuit, function(def)
		return table.find(spec.types, def.id) ~= nil or table.find(spec.types, def.sim) ~= nil
	end)
	if n >= (spec.min or 1) then return true, "Uses the required parts" end
	return false, spec.text or ("Use at least " .. (spec.min or 1) .. " × " .. table.concat(spec.types, "/"))
end

T.seriesLeds = function(state, spec)
	local r, circuit = makeRunner(state)
	run(r, 0.3)
	local leds = compsOf(circuit, isLed)
	local currents = {}
	for _, c in ipairs(leds) do
		local st = r.solver:State(c.id)
		if st.on and not st.failed then table.insert(currents, st.i) end
	end
	if #currents < spec.count then return false, "Need " .. spec.count .. " lit LEDs in series" end
	-- series: same current and anode of one shares a net with cathode of the next
	for i = 2, #currents do
		if math.abs(currents[i] - currents[1]) > 0.0005 then return false, "LEDs carry different currents, so they are not in series" end
	end
	local nets = r.solver.nets.pinNet
	local chained = 0
	for _, a in ipairs(leds) do
		for _, b in ipairs(leds) do
			if a ~= b and nets[a.id].K == nets[b.id].A then
				chained += 1
			end
		end
	end
	if chained < spec.count - 1 then return false, "Connect each LED's cathode to the next LED's anode" end
	return true, string.format("%d LEDs in series at %.1f mA", #currents, currents[1] * 1000)
end

T.parallelLeds = function(state, spec)
	local r, circuit = makeRunner(state)
	run(r, 0.3)
	local nets = r.solver.nets.pinNet
	local groups = {}
	for _, c in ipairs(compsOf(circuit, isLed)) do
		local st = r.solver:State(c.id)
		if st.on and not st.failed then
			local key = nets[c.id].A .. ":" .. nets[c.id].K
			groups[key] = (groups[key] or 0) + 1
		end
	end
	for _, n in pairs(groups) do
		if n >= spec.count then return true, n .. " lit LEDs share both anode and cathode nets" end
	end
	return false, "Need " .. spec.count .. " lit LEDs connected side-by-side (same anode net, same cathode net)"
end

T.divider = function(state, spec)
	local r, circuit = makeRunner(state)
	run(r, 0.2)
	local resistorNets = {}
	for _, c in
		ipairs(compsOf(circuit, function(def)
			return def.sim == "resistor" or def.sim == "pot"
		end))
	do
		for _, n in pairs(r.solver.nets.pinNet[c.id]) do
			resistorNets[n] = (resistorNets[n] or 0) + 1
		end
	end
	local best = nil
	for net, count in pairs(resistorNets) do
		if count >= 2 then
			local v = r.solver:NetVoltage(net)
			if v >= spec.min and v <= spec.max then return true, string.format("Divider output %.2f V", v) end
			if v > 0.05 and v < (r.circuit.bench.psuVoltage - 0.05) then best = v end
		end
	end
	return false,
		string.format("No resistor junction between %.2f V and %.2f V%s", spec.min, spec.max, best and string.format(" (closest: %.2f V)", best) or "")
end

-- Behaviour must change with an input: buttons/switches/sensor props are forced to each state.
local function ledStatesWith(state, setter, program, seconds, outputKind)
	local r, circuit = makeRunner(state, program, setter)
	if not r then return nil, circuit end
	run(r, seconds or 0.4)
	local on = {}
	for _, c in
		ipairs(compsOf(circuit, function(def)
			if outputKind then return def.loadKind == outputKind end
			return isLed(def) or def.sim == "load" or def.sim == "rgbled"
		end))
	do
		local st = r.solver:State(c.id)
		on[c.id] = st and (st.on or (st.i or 0) > 0.002) and not st.failed or false
	end
	return on, r
end

local function setAll(simType, prop, value)
	return function(circuit)
		for _, c in pairs(circuit.comps) do
			local def = Registry.Get(c.type)
			if def.sim == simType or def.id == simType then c.props[prop] = value end
		end
	end
end

-- Every input of one kind (buttons, switches) is set on its own: for each combination of up to 3 inputs, the
-- output must be lit exactly when spec.mode says so: "all" (AND: every input on) or "any" (OR: at least one).
-- Unlike inputControls this tells series from parallel wiring.
T.inputLogic = function(state, spec)
	local base = Model.Deserialize(state.circuit)
	local inputs = compsOf(base, function(def)
		return def.id == spec.input or def.sim == spec.input
	end)
	table.sort(inputs, function(a, b)
		return (tonumber(string.sub(a.id, 2)) or 0) < (tonumber(string.sub(b.id, 2)) or 0)
	end)
	local need = spec.count or 2
	if #inputs < need then return false, string.format("Use %d × %s", need, spec.input) end
	local n = math.min(#inputs, 3)
	local wordOn = spec.onWord or "pressed"
	for mask = 0, 2 ^ n - 1 do
		local setOn, countOn = {}, 0
		for i = 1, n do
			local on = bit32.extract(mask, i - 1, 1) == 1
			setOn[inputs[i].id] = on
			if on then
				countOn += 1
			end
		end
		local states = ledStatesWith(state, function(circuit)
			for id, on in pairs(setOn) do
				local c = circuit.comps[id]
				if c then c.props[spec.prop] = on and spec.on or spec.off end
			end
		end, nil, spec.seconds)
		if not states then return false, "Bench is empty" end
		local lit = false
		for _, v in pairs(states) do
			if v then lit = true end
		end
		local want = (spec.mode == "all" and countOn == n) or (spec.mode == "any" and countOn > 0)
		if lit ~= want then
			return false,
				string.format(
					"With %d of %d %s %s, the light is %s (it should be %s)",
					countOn,
					n,
					spec.input,
					wordOn,
					lit and "on" or "off",
					want and "on" or "off"
				)
		end
	end
	return true, string.format("Works for all %d combinations of the %s", 2 ^ n, spec.input)
end

-- An input (pot position, sensor) must really dim the LED: the brightest LED's current at prop = a and prop = b
-- differ by at least spec.ratio.
T.dimmer = function(state, spec)
	local function current(v)
		local r, circuit = makeRunner(state, nil, setAll(spec.input, spec.prop, v))
		if not r then return 0 end
		run(r, 0.3)
		local best = 0
		for _, c in ipairs(compsOf(circuit, isLed)) do
			local st = r.solver:State(c.id)
			if st and not st.failed then best = math.max(best, st.i or 0) end
		end
		return best
	end
	local a, b = current(spec.a), current(spec.b)
	local hi, lo = math.max(a, b), math.min(a, b)
	if hi < 0.002 then return false, "The LED never lights up properly" end
	if hi < (spec.ratio or 3) * math.max(lo, 1e-6) then
		return false, string.format("Turning the knob only changes the LED from %.1f to %.1f mA", lo * 1000, hi * 1000)
	end
	return true, string.format("The LED goes from %.1f to %.1f mA", lo * 1000, hi * 1000)
end

T.inputControls = function(state, spec)
	local input = spec.input -- "button" | "spdt" | "ldr" | "pir" | "thermistor" ...
	local prop, a, b = spec.prop, spec.a, spec.b
	-- spec.outputKind limits the outputs that count to one load kind (e.g. the plot gate)
	local offStates, err = ledStatesWith(state, setAll(input, prop, a), spec.program, spec.seconds, spec.outputKind)
	if not offStates then return false, err end
	local onStates = ledStatesWith(state, setAll(input, prop, b), spec.program, spec.seconds, spec.outputKind)
	for id, v in pairs(onStates) do
		if v ~= offStates[id] and v == true then return true, "Output responds to the " .. input end
	end
	return false, spec.text or ("The output does not change when the " .. input .. " changes")
end

T.capacitorTau = function(state, spec)
	local r, circuit = makeRunner(state)
	local caps = compsOf(circuit, function(def)
		return def.sim == "capacitor"
	end)
	if #caps == 0 then return false, "Add a capacitor" end
	local cap = caps[1]
	local samples = {}
	run(r, spec.window or 6, function(t)
		local st = r.solver:State(cap.id)
		table.insert(samples, { t = t, v = st and math.abs(st.v) or 0 })
	end)
	local final = samples[#samples].v
	if final < 0.5 then return false, "The capacitor never charges. Is it connected through a resistor to the supply?" end
	for _, s in ipairs(samples) do
		if s.v >= final * 0.632 then
			if s.t >= spec.min and s.t <= spec.max then return true, string.format("Time constant ≈ %.2f s", s.t) end
			return false, string.format("Time constant ≈ %.2f s; target is %.1f–%.1f s (τ = R·C)", s.t, spec.min, spec.max)
		end
	end
	return false, "Capacitor did not settle within the test window"
end

local function countToggles(r, circuit, seconds, pick)
	local last, toggles = {}, 0
	run(r, seconds, function()
		for _, c in ipairs(compsOf(circuit, pick)) do
			local st = r.solver:State(c.id)
			local on = st and st.on and not st.failed or false
			if last[c.id] ~= nil and last[c.id] ~= on then
				toggles += 1
			end
			last[c.id] = on
		end
	end)
	return toggles
end

T.oscillates = function(state, spec)
	local r, circuit = makeRunner(state, spec.program)
	if not r then return false, circuit end
	local seconds = spec.seconds or 4
	local toggles = countToggles(r, circuit, seconds, isLed)
	local perr = programError(r)
	if perr then return false, perr end
	local hz = toggles / 2 / seconds
	if hz >= spec.minHz and hz <= spec.maxHz then return true, string.format("Blinking at ≈ %.2f Hz", hz) end
	if toggles == 0 then return false, "No LED is changing state" end
	return false, string.format("Blinking at ≈ %.2f Hz; target %.2f–%.2f Hz", hz, spec.minHz, spec.maxHz)
end

T.regulator = function(state, spec)
	local r, circuit = makeRunner(state)
	run(r, 0.3)
	for _, c in
		ipairs(compsOf(circuit, function(def)
			return def.sim == "regulator"
		end))
	do
		local st = r.solver:State(c.id)
		if st and st.mode == "reg" and math.abs(st.v - spec.vout) < 0.15 and st.i > (spec.minLoad or 0.005) then
			return true, string.format("Regulated %.2f V at %.0f mA", st.v, st.i * 1000)
		end
	end
	return false, string.format("Need a regulator delivering %.1f V to a load (≥ %.0f mA)", spec.vout, (spec.minLoad or 0.005) * 1000)
end

T.opampGain = function(state, spec)
	local r, circuit = makeRunner(state, false, function(c)
		c.bench.genOn = true
		c.bench.genWave = "sine"
		c.bench.genFreq = 1
		c.bench.genAmp = spec.inputPP or 0.4
		c.bench.genOffset = spec.offset or 1.5
	end)
	local amps = compsOf(circuit, function(def)
		return def.sim == "opamp2"
	end)
	if #amps == 0 then return false, "Add an LM358" end
	local a = amps[1]
	local lo, hi, ilo, ihi = math.huge, -math.huge, math.huge, -math.huge
	run(r, 2, function(t)
		if t > 0.5 then
			local vo = r.solver:PinVoltage(a.id, "OUT1")
			local vi = r.solver:VoltageAt("GEN:OUT") or 0
			lo, hi = math.min(lo, vo), math.max(hi, vo)
			ilo, ihi = math.min(ilo, vi), math.max(ihi, vi)
		end
	end)
	local gain = (hi - lo) / math.max(1e-6, ihi - ilo)
	if math.abs(gain - spec.gain) <= spec.gain * (spec.tol or 0.15) then return true, string.format("Measured gain %.2f", gain) end
	return false,
		string.format(
			"Measured gain %.2f (target %.1f ± %d%%). Drive IN1+ from the function generator.",
			gain,
			spec.gain,
			math.floor((spec.tol or 0.15) * 100)
		)
end

----------------------------------------------------------------- tier 3-4: programs
T.serialContains = function(state, spec)
	local r, err = makeRunner(state, true)
	if not r then return false, err end
	run(r, spec.seconds or 2)
	local perr = programError(r)
	if perr then return false, perr end
	for _, l in ipairs(r.serialOut) do
		if string.find(string.lower(l.text), string.lower(spec.text), 1, true) then return true, "Serial output OK" end
	end
	return false, "Serial monitor never printed '" .. spec.text .. "'"
end

T.serialTracks = function(state, spec)
	-- printed numbers must rise when the sensor input rises
	local function lastNumber(value)
		local r, err = makeRunner(state, true, setAll(spec.input, spec.prop, value))
		if not r then return nil, err end
		run(r, spec.seconds or 1.5)
		local perr = programError(r)
		if perr then return nil, perr end
		for i = #r.serialOut, 1, -1 do
			local n = tonumber(string.match(r.serialOut[i].text, "%-?%d+%.?%d*"))
			if n then return n end
		end
		return nil, "Print the sensor reading to the Serial monitor"
	end
	local lo, e1 = lastNumber(spec.a)
	if not lo then return false, e1 end
	local hi, e2 = lastNumber(spec.b)
	if not hi then return false, e2 end
	if hi > lo + (spec.minDelta or 0.5) then return true, string.format("Reading changes %.1f → %.1f", lo, hi) end
	return false, string.format("Reading did not follow the sensor (%.1f → %.1f)", lo, hi)
end

T.pwmLevels = function(state, spec)
	local r, circuit = makeRunner(state, true)
	if not r then return false, circuit end
	local levels = {}
	run(r, spec.seconds or 3, function()
		for _, c in ipairs(compsOf(circuit, isLed)) do
			local st = r.solver:State(c.id)
			if st and st.on then levels[math.floor(st.level * 10)] = true end
		end
	end)
	local n = 0
	for _ in pairs(levels) do
		n += 1
	end
	if n >= (spec.min or 5) then return true, n .. " brightness levels seen" end
	return false, "LED brightness only took " .. n .. " level(s). Use analogWrite on a PWM pin."
end

T.rgbColors = function(state, spec)
	local r, circuit = makeRunner(state, true)
	if not r then return false, circuit end
	local seen = {}
	run(r, spec.seconds or 4, function()
		for _, c in
			ipairs(compsOf(circuit, function(def)
				return def.sim == "rgbled"
			end))
		do
			local st = r.solver:State(c.id)
			if st and st.levels then
				local key = (st.levels.R > 0.1 and "R" or "") .. (st.levels.G > 0.1 and "G" or "") .. (st.levels.B > 0.1 and "B" or "")
				if key ~= "" then seen[key] = true end
			end
		end
	end)
	local n = 0
	for _ in pairs(seen) do
		n += 1
	end
	if n >= (spec.min or 3) then return true, n .. " colours shown" end
	return false, "Only " .. n .. " colour(s) seen on the RGB LED"
end

T.servoSweep = function(state, spec)
	local r, err = makeRunner(state, true)
	if not r then return false, err end
	local lo, hi = 999, -1
	run(r, spec.seconds or 4, function()
		for _, a in pairs(r.servos) do
			lo, hi = math.min(lo, a), math.max(hi, a)
		end
	end)
	if hi - lo >= (spec.range or 150) then return true, string.format("Servo swept %d°–%d°", lo, hi) end
	return false, "Servo range " .. math.max(0, hi - lo) .. "°: sweep further, and is SIG wired to the pin you write?"
end

T.lcdShows = function(state, spec)
	local r, err = makeRunner(state, true)
	if not r then return false, err end
	run(r, spec.seconds or 1.5)
	local perr = programError(r)
	if perr then return false, perr end
	local text = r.lcd.lines[1] .. "\n" .. r.lcd.lines[2]
	if string.find(string.lower(text), string.lower(spec.text), 1, true) then return true, "LCD shows the text" end
	return false, "LCD shows '" .. text:gsub("\n", " / ") .. "'"
end

T.trafficLight = function(state, spec)
	local r, circuit = makeRunner(state, true)
	if not r then return false, circuit end
	local leds = compsOf(circuit, isLed)
	if #leds < 3 then return false, "Use three LEDs (red, yellow, green)" end
	local patterns, violations = {}, 0
	run(r, spec.seconds or 12, function()
		local onCount, key = 0, ""
		for _, c in ipairs(leds) do
			local st = r.solver:State(c.id)
			if st.on then
				onCount += 1
				key ..= c.type .. ";"
			end
		end
		if onCount == 0 or onCount > 2 then
			violations += 1
		end
		patterns[key] = true
	end)
	local n = 0
	for k in pairs(patterns) do
		if k ~= "" then
			n += 1
		end
	end
	if n >= 3 and violations < 6 then return true, n .. " light phases cycled" end
	return false, string.format("Need ≥ 3 phases with 1–2 lamps lit at a time (phases %d, invalid samples %d)", n, violations)
end

T.loadDriven = function(state, spec)
	local r, circuit = makeRunner(state, spec.program)
	if not r then return false, circuit end
	run(r, spec.seconds or 1)
	for _, c in
		ipairs(compsOf(circuit, function(def)
			return def.sim == "load" and (spec.kind == nil or def.loadKind == spec.kind)
		end))
	do
		local st = r.solver:State(c.id)
		if st and st.on then
			-- must flow through a transistor, not straight out of a GPIO
			local driven = false
			for _, q in
				ipairs(compsOf(circuit, function(def)
					return def.sim == "npn" or def.sim == "nmos" or def.sim == "pnp" or def.sim == "pmos" or def.sim == "relay"
				end))
			do
				local qs = r.solver:State(q.id)
				if qs and qs.on then driven = true end
			end
			if driven or not spec.viaSwitch then return true, string.format("%s running at %.0f mA", Registry.Get(c.type).name, st.i * 1000) end
			return false, "Drive the load through a transistor or relay"
		end
	end
	return false, "The " .. (spec.kind or "load") .. " is not running"
end

T.piFile = function(state, spec)
	local r, err = makeRunner(state, true)
	if not r then return false, err end
	run(r, spec.seconds or 4)
	local perr = programError(r)
	if perr then return false, perr end
	local ok, data = r.fs:Read(spec.path)
	if not ok then return false, "File " .. spec.path .. " was not created" end
	local lines = 0
	for _ in string.gmatch(data, "[^\n]+") do
		lines += 1
	end
	if lines >= (spec.minLines or 1) then return true, spec.path .. " has " .. lines .. " lines" end
	return false, spec.path .. " has only " .. lines .. " line(s)"
end

T.netSends = function(state, spec)
	local r, err = makeRunner(state, true)
	if not r then return false, err end
	local sent = 0
	run(r, spec.seconds or 3, function()
		sent += #r.netOut
		r.netOut = {}
	end)
	if sent >= (spec.min or 3) then return true, sent .. " messages sent" end
	return false, "Only " .. sent .. " network message(s) sent"
end

----------------------------------------------------------------- tier 5-6: digital
T.truthTable = function(state, spec)
	local g = Graph.Deserialize(state.graph)
	local tt, err = Graph.TruthTable(g)
	if not tt then return false, err[1].msg end
	if #tt.inputs ~= #spec.inputs then return false, "Use exactly " .. #spec.inputs .. " inputs named " .. table.concat(spec.inputs, ", ") end
	for i, name in ipairs(spec.inputs) do
		if tt.inputs[i] ~= name then return false, "Name your inputs " .. table.concat(spec.inputs, ", ") end
	end
	for _, name in ipairs(spec.outputs) do
		if not table.find(tt.outputs, name) then return false, "Missing output '" .. name .. "'" end
	end
	for _, row in ipairs(tt.rows) do
		local inputs = {}
		for i, name in ipairs(tt.inputs) do
			inputs[name] = row.ins[i]
		end
		local expected = spec.fn(inputs)
		for name, v in pairs(expected) do
			local idx = table.find(tt.outputs, name)
			if row.outs[idx] ~= v then
				local desc = {}
				for i, n in ipairs(tt.inputs) do
					table.insert(desc, n .. "=" .. row.ins[i])
				end
				return false, string.format("Wrong output %s=%d for %s (expected %d)", name, row.outs[idx], table.concat(desc, " "), v)
			end
		end
	end
	return true, "Truth table matches (" .. #tt.rows .. " rows)"
end

-- Drive HDL (or a compiled logic graph) with vectors. spec.vectors = { {set = {...}, clocks = n?, expect = {...}} }
T.hdlVectors = function(state, spec)
	local sim, errs
	if spec.source == "graph" then
		sim, _, errs = Graph.Compile(Graph.Deserialize(state.graph))
	else
		local src = state.code and state.code.verilite or ""
		if src == "" then return false, "Write your design in the HDL editor" end
		sim, _, errs = VL.Compile(HdlLib.ResolveFor(src) .. "\n" .. src, spec.top)
	end
	if not sim then return false, "Compile error at line " .. tostring(errs[1].line) .. ": " .. errs[1].msg end
	for _, p in ipairs(spec.ports or {}) do
		if not sim.d.signals[p] then return false, "Your top module needs a port named '" .. p .. "'" end
	end
	for i, vec in ipairs(spec.vectors) do
		for k, v in pairs(vec.set or {}) do
			sim:Set(k, v)
		end
		local ok, err
		if vec.clocks then
			ok, err = sim:Clock(spec.clock or "clk", vec.clocks)
		else
			ok, err = sim:Advance(1)
		end
		if not ok then return false, "Simulation error: " .. tostring(err.msg) end
		for k, v in pairs(vec.expect or {}) do
			local got = sim:Get(k)
			if got ~= v then return false, string.format("Test %d: %s = %d, expected %d", i, k, got, v) end
		end
	end
	return true, "All " .. #spec.vectors .. " test vectors pass"
end

T.cpuProgram = function(state, spec)
	local bytes, errs = Asm.Assemble(state.code and state.code.asm or "")
	if not bytes then return false, "Assembler: line " .. errs[1].line .. ": " .. errs[1].msg end
	local src = HdlLib.ResolveFor("ohm8_cpu")
		.. "\nmodule top(input clk, input rst, input [7:0] inp, output [7:0] out, output h);\n  ohm8_cpu cpu(.clk(clk), .rst(rst), .in_port(inp), .out_port(out), .halted(h));\nendmodule\n"
	local sim = VL.Compile(src, "top")
	local mem = sim.d.signals["cpu.mem"].mem
	for i = 1, 256 do
		mem[i] = bytes[i]
	end
	sim:Set("inp", spec.input or 0)
	sim:Set("rst", 1)
	sim:Clock("clk", 1)
	sim:Set("rst", 0)
	local outs, last = {}, nil
	for _ = 1, spec.maxCycles or 3000 do
		sim:Clock("clk", 1)
		local o = sim:Get("out")
		if o ~= last then
			table.insert(outs, o)
			last = o
		end
		if sim:Get("h") == 1 then break end
	end
	if sim:Get("h") ~= 1 then return false, "Program did not reach HLT within " .. (spec.maxCycles or 3000) .. " cycles" end
	local got = table.concat(outs, ",")
	local want = table.concat(spec.outputs, ",")
	if string.find("," .. got .. ",", "," .. want .. ",", 1, true) then return true, "Output port showed " .. want end
	return false, "Output sequence was " .. got .. ", expected to contain " .. want
end

----------------------------------------------------------------- tier 1 & 7: soldering / PCB
T.solderBoard = function(state, spec)
	local s = state.solder
	if not s or not s.done then return false, "Finish soldering a board at a soldering station" end
	if (s.template or "") ~= spec.template then return false, "Solder the '" .. spec.template .. "' board" end
	if s.quality < spec.minQuality then
		return false, string.format("Board quality %d%% (need %d%%). Inspect and rework weak joints.", s.quality, spec.minQuality)
	end
	if not s.tested then return false, "Run the board tester" end
	return true, string.format("Board passed test at %d%% quality", s.quality)
end

T.pcbDesign = function(state, spec)
	local p = state.pcbResult
	if not p then return false, "Run Design Rule Check in the PCB editor" end
	if spec.template and p.template ~= spec.template then return false, "Design the '" .. spec.template .. "' board" end
	if p.unrouted > 0 then return false, p.unrouted .. " connection(s) are still unrouted" end
	if p.drcErrors > 0 then return false, p.drcErrors .. " DRC error(s)" end
	if spec.manufactured and not p.manufactured then return false, "Send the board to manufacturing" end
	if spec.maxLayers and p.layers > spec.maxLayers then return false, "Use at most " .. spec.maxLayers .. " copper layer(s)" end
	return true, "Board is fully routed and DRC-clean"
end

----------------------------------------------------------------- entry point
-- Returns passed, results = { {ok, text} }
function Checks.Run(mission, state)
	local results = {}
	local all = true
	for _, spec in ipairs(mission.checks) do
		local fn = T[spec.type]
		local ok, text
		if not fn then
			ok, text = false, "Unknown check " .. tostring(spec.type)
		else
			local pok, a, b = pcall(fn, state, spec)
			if pok then
				ok, text = a, b
			else
				ok, text = false, "Check failed to run: " .. tostring(a)
			end
		end
		table.insert(results, { ok = ok == true, text = spec.label and (spec.label .. ": " .. tostring(text)) or tostring(text) })
		if not ok then all = false end
	end
	return all, results
end

return Checks
