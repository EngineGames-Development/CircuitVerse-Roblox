-- CircuitVerse BenchRunner: couples one circuit, its circuit solver, and the program running on the
-- bench's computing board (CLite on Uno/S3, PyLite on the Pi, VeriLite on the FPGA) onto a single
-- simulation clock. Used by clients for live interaction and by the server for mission
-- verification (headless, deterministic).
local Config = require(script.Parent.Parent.Shared.Config)
local Registry = require(script.Parent.Parent.Shared.ComponentRegistry)
local Solver = require(script.Parent.CircuitSolver)
local API = require(script.Parent.HardwareAPI)
local CParser = require(script.Parent.Parent.Languages.CLiteParser)
local PyParser = require(script.Parent.Parent.Languages.PyLiteParser)
local Runtime = require(script.Parent.Parent.Languages.Runtime)
local VL = require(script.Parent.Parent.Languages.VeriLite)
local HdlLib = require(script.Parent.Parent.Languages.HdlLibrary)

local Runner = {}
Runner.__index = Runner

local MAX_SERIAL = 300
local SCOPE_SAMPLES = 400

function Runner.new(circuit)
	local self = setmetatable({}, Runner)
	self.solver = Solver.new()
	self.time = 0
	self.running = true
	self.serialOut = {}
	self.serialPartial = ""
	self.serialIn = {}
	self.netOut = {}
	self.netIn = {}
	self.lcd = { lines = { "", "" }, col = 0, row = 0, backlight = true }
	self.oled = { ops = {}, shown = {} }
	self.servos = {}
	self.tones = {}
	self.modes = {}
	self.lastFall = {}
	self.scope = { channels = {}, samples = {}, sampleEvery = 1, counter = 0 }
	self.fpgaIO = { sw = 0, btn = 0, led = 0, seg = 0, an = 0, clockHz = 1000 }
	self.adcBitsOverride = nil
	if circuit then self:SetCircuit(circuit) end
	return self
end

function Runner:SetCircuit(circuit)
	self.circuit = circuit
	self.solver:SetCircuit(circuit)
	self.board = nil
	for _, c in pairs(circuit.comps) do
		local def = Registry.Get(c.type)
		if def and def.sim == "mcu" then
			self.board = c
			self.boardDef = def
		end
	end
	if not self.board then
		self.program = nil
		self.rt = nil
		self.fpga = nil
	end
end

----------------------------------------------------------------- pin helpers
function Runner:PinName(n: number, line: number?): string
	local def = self.boardDef
	if not def then Runtime.Error(line, "No computing board on this bench") end
	local name
	if def.id == "board_uno" then
		if n >= 0 and n <= 13 then
			name = "D" .. n
		elseif n >= 14 and n <= 19 then
			name = "A" .. (n - 14)
		end
	elseif def.id == "board_s3" then
		name = "IO" .. n
	elseif def.id == "board_pi" then
		name = "GPIO" .. n
	else
		name = "IO" .. n
	end
	if not name or not Registry.PinIndex(def, name) then Runtime.Error(line, "Pin " .. tostring(n) .. " does not exist on " .. def.name) end
	return name :: string
end

function Runner:Drive(name: string, drive)
	local d = self.solver.pinDrive[self.board.id]
	if not d then
		d = {}
		self.solver.pinDrive[self.board.id] = d
	end
	d[name] = drive
end

function Runner:PinVolts(name: string): number
	return self.solver:PinVoltage(self.board.id, name) - self.solver:PinVoltage(self.board.id, "GND")
end

function Runner:PinNet(name: string): number?
	return self.solver.nets.pinNet[self.board.id] and self.solver.nets.pinNet[self.board.id][name]
end

-- components with pin `pinName` on the same net as board pin `boardPin`
function Runner:Attached(boardPin: string, sim: string, pinName: string)
	local net = self:PinNet(boardPin)
	local out = {}
	if not net then return out end
	for _, p in ipairs(self.solver.nets.nets[net].pins) do
		local c = self.circuit.comps[p.comp]
		local def = c and Registry.Get(c.type)
		if def and def.sim == sim and p.pin == pinName then table.insert(out, c) end
	end
	return out
end

----------------------------------------------------------------- HAL
function Runner:BuildHal()
	local hal = {}
	local logicV = self.boardDef.mcu.logicV
	hal.pinMode = function(n, mode, line)
		local name = self:PinName(n, line)
		self.modes[name] = mode
		if mode == 1 then
			self:Drive(name, { mode = "out", level = false })
		elseif mode == 2 then
			self:Drive(name, { mode = "pullup" })
		else
			self:Drive(name, nil)
		end
	end
	hal.digitalWrite = function(n, v, line)
		local name = self:PinName(n, line)
		local mode = self.modes[name]
		if mode == 1 then
			local prev = self.solver.pinDrive[self.board.id] and self.solver.pinDrive[self.board.id][name]
			if prev and prev.level and not v then self.lastFall[name] = self.time end
			self:Drive(name, { mode = "out", level = v })
		else
			-- Arduino behaviour: writing an input enables/disables its pull-up
			self:Drive(name, v and { mode = "pullup" } or nil)
		end
	end
	hal.digitalRead = function(n, line)
		local name = self:PinName(n, line)
		return self:PinVolts(name) > logicV / 2
	end
	hal.setAdcBits = function(bits)
		self.adcBitsOverride = math.clamp(math.floor(bits), 8, 12)
	end
	hal.analogRead = function(n, line)
		local def = self.boardDef
		local bits = self.adcBitsOverride or def.mcu.adcBits
		if bits == 0 then Runtime.Error(line, def.name .. " has no analog inputs (use an external ADC)") end
		local name
		if def.id == "board_uno" then
			if n >= 0 and n <= 5 then
				name = "A" .. n
			elseif n >= 14 and n <= 19 then
				name = "A" .. (n - 14)
			end
		else
			name = "IO" .. n
			local idx = Registry.PinIndex(def, name)
			if not idx or not def.pins[idx].analog then name = nil end
		end
		if not name then Runtime.Error(line, "Pin " .. n .. " is not an analog input on " .. def.name) end
		local v = math.clamp(self:PinVolts(name :: string) / logicV, 0, 1)
		return math.floor(v * (2 ^ bits - 1) + 0.5)
	end
	hal.analogWrite = function(n, value, line)
		local name = self:PinName(n, line)
		local def = self.boardDef
		local pwmOk = def.mcu.pwmAll or (def.mcu.pwm and table.find(def.mcu.pwm, n) ~= nil)
		self.modes[name] = 1
		if not pwmOk then
			self:Drive(name, { mode = "out", level = value >= 128 })
			return
		end
		if value <= 0 then
			self:Drive(name, { mode = "out", level = false })
		elseif value >= 255 then
			self:Drive(name, { mode = "out", level = true })
		else
			self:Drive(name, { mode = "pwm", duty = value / 255 })
		end
	end
	hal.resetPins = function()
		self.solver.pinDrive[self.board.id] = {}
		self.modes = {}
	end
	hal.tone = function(n, freq, durMs, line)
		local name = self:PinName(n, line)
		for _, side in ipairs({ "+", "-" }) do
			for _, c in ipairs(self:Attached(name, "load", side)) do
				self.tones[c.id] = freq > 0 and { freq = freq, untilT = durMs and (self.time + durMs / 1000) or nil } or nil
			end
		end
		self.modes[name] = 1
		self:Drive(name, freq > 0 and { mode = "pwm", duty = 0.5 } or { mode = "out", level = false })
	end
	hal.pulseIn = function(n, level, line)
		local echoPin = self:PinName(n, line)
		-- the only pulse source is an ultrasonic ECHO, which idles LOW and pulses HIGH: waiting for a LOW
		-- pulse times out, which Arduino reports as 0 (and the trigger stays unconsumed)
		if level == false then return 0 end
		for _, c in ipairs(self:Attached(echoPin, "ultrasonic", "ECHO")) do
			local dev = self.solver.byId[c.id]
			if dev and dev.powered then
				-- the TRIG input must have seen a recent high->low pulse from a board pin
				local trigNet = self.solver.nets.pinNet[c.id]["TRIG"]
				for pin, t in pairs(self.lastFall) do
					if self:PinNet(pin) == trigNet and self.time - t < 0.05 then
						self.lastFall[pin] = nil
						return math.floor(c.props.distance * 2 / 0.0343)
					end
				end
			end
		end
		return 0
	end
	hal.servoWrite = function(n, angle, line)
		local name = self:PinName(n, line)
		for _, c in ipairs(self:Attached(name, "servo", "SIG")) do
			self.servos[c.id] = angle
		end
	end
	hal.serialBegin = function() end
	hal.serialWrite = function(text: string, newline: boolean)
		self.serialPartial ..= text
		if #self.serialPartial > 512 then self.serialPartial = string.sub(self.serialPartial, -512) end
		if newline then
			table.insert(self.serialOut, { t = self.time, text = self.serialPartial })
			self.serialPartial = ""
			if #self.serialOut > MAX_SERIAL then table.remove(self.serialOut, 1) end
			self.serialDirty = true
		end
	end
	hal.serialAvailable = function()
		local n = 0
		for _, l in ipairs(self.serialIn) do
			n += #l + 1
		end
		return n
	end
	hal.serialRead = function()
		local l = self.serialIn[1]
		if not l then return -1 end
		if #l == 0 then
			table.remove(self.serialIn, 1)
			return 10
		end
		self.serialIn[1] = string.sub(l, 2)
		return string.byte(l, 1)
	end
	hal.serialReadLine = function()
		return table.remove(self.serialIn, 1) or ""
	end
	hal.bus = function(kind: string)
		local mcu = self.boardDef.mcu
		if not mcu.sda or not mcu.scl then return nil end
		local sdaNet, sclNet = self:PinNet(mcu.sda), self:PinNet(mcu.scl)
		for _, c in pairs(self.circuit.comps) do
			local def = Registry.Get(c.type)
			if def.sim == "busdevice" and def.bus == kind then
				local pn = self.solver.nets.pinNet[c.id]
				local dev = self.solver.byId[c.id]
				if pn.SDA == sdaNet and pn.SCL == sclNet and dev and dev.powered then return self:BusApi(c, kind) end
			end
		end
		return nil
	end
	hal.netSend = function(ch: string, msg: string, line)
		if #self.netOut >= 20 then Runtime.Error(line, "Network send buffer full (max 20 messages per tick)") end
		table.insert(self.netOut, { ch = string.sub(ch, 1, 24), msg = string.sub(msg, 1, 200) })
	end
	hal.netAvailable = function(ch: string)
		local q = self.netIn[ch]
		return q and #q or 0
	end
	hal.netRead = function(ch: string)
		local q = self.netIn[ch]
		return q and table.remove(q, 1) or ""
	end
	return hal
end

function Runner:BusApi(comp, kind)
	if kind == "imu" or kind == "env" then
		return {
			read = function(f)
				return comp.props[f] or 0
			end,
		}
	elseif kind == "lcd" then
		local lcd = self.lcd
		return {
			clear = function()
				lcd.lines = { "", "" }
				lcd.col, lcd.row = 0, 0
			end,
			backlight = function(on)
				lcd.backlight = on
			end,
			setCursor = function(c, r)
				lcd.col, lcd.row = math.clamp(c, 0, 15), math.clamp(r, 0, 1)
			end,
			print = function(s)
				local lineText = lcd.lines[lcd.row + 1]
				lineText = lineText .. string.rep(" ", math.max(0, lcd.col - #lineText))
				local new = string.sub(lineText, 1, lcd.col) .. s .. string.sub(lineText, lcd.col + #s + 1)
				lcd.lines[lcd.row + 1] = string.sub(new, 1, 16)
				lcd.col = math.min(16, lcd.col + #s)
			end,
		}
	elseif kind == "oled" then
		local o = self.oled
		local function push(op)
			if #o.ops < 300 then table.insert(o.ops, op) end
		end
		return {
			clear = function()
				o.ops = {}
			end,
			text = function(x, y, s)
				push({ "t", x, y, string.sub(s, 1, 21) })
			end,
			pixel = function(x, y)
				push({ "p", x, y })
			end,
			rect = function(x, y, w, h)
				push({ "r", x, y, w, h })
			end,
			show = function()
				o.shown = table.clone(o.ops)
				o.version = (o.version or 0) + 1
			end,
		}
	end
	return nil
end

----------------------------------------------------------------- programs
-- Compile and load a program for the bench's board. Returns ok, errors({line,msg}), info.
function Runner:LoadProgram(lang: string, src: string)
	self:StopProgram()
	if not self.board then return false, { { line = 0, msg = "Place a computing board (Volta Uno, S3, Pi or FPGA) on the bench first" } } end
	local def = self.boardDef
	if def.mcu.fpga then
		if lang ~= "verilite" then return false, { { line = 0, msg = "The FPGA board is programmed in VeriLite HDL" } } end
		local full = HdlLib.ResolveFor(src) .. "\n" .. src
		local parsed, perr = VL.Parse(full)
		if not parsed then return false, { perr } end
		local top = parsed.order[#parsed.order]
		local design, eerr = VL.Elaborate(parsed, top)
		if not design then return false, { eerr } end
		self.fpga = { design = design, sim = VL.NewSim(design), report = design:Synthesize() }
		self.program = { lang = lang }
		return true, nil, self.fpga.report
	end
	if def.mcu.computer and lang ~= "pylite" then return false, { { line = 0, msg = "The Volta Pi runs PyLite programs" } } end
	if not def.mcu.computer and lang ~= "clite" then return false, { { line = 0, msg = def.name .. " is programmed in CLite" } } end
	local prog, err
	if lang == "clite" then
		prog, err = CParser.Parse(src)
	else
		prog, err = PyParser.Parse(src)
	end
	if not prog then return false, { err } end
	local hal = self:BuildHal()
	self.hal = hal
	local natives, modules, constants
	if lang == "clite" then
		natives = API.BuildC(hal)
		constants = table.clone(API.CConstants)
		constants.LED_BUILTIN = def.mcu.led or 13
	else
		natives, modules = API.BuildPy(hal, self.fs)
	end
	self.rt = Runtime.new(prog, { natives = natives, modules = modules, constants = constants, stepsPerTick = def.mcu.computer and 900 or 500 })
	self.program = { lang = lang }
	return true, nil
end

function Runner:StartProgram()
	if self.rt then
		self.modes = {}
		if self.board then self.solver.pinDrive[self.board.id] = {} end
		-- settle the circuit once so peripherals know whether they are powered at boot
		self.solver:Step(0.001)
		self.rt.clock = self.time
		self.rt:Start()
	elseif self.fpga then
		self.fpga.running = true
	end
end

function Runner:StopProgram()
	if self.rt then self.rt:Stop() end
	self.rt = nil
	if self.fpga then self.fpga.running = false end
	self.fpga = nil
	if self.board then self.solver.pinDrive[self.board.id] = {} end
	self.tones = {}
end

function Runner:ProgramStatus()
	if self.rt then return self.rt.status, self.rt.error end
	if self.fpga then return self.fpga.running and (self.fpga.error and "error" or "running") or "ready", self.fpga.error end
	return "none", nil
end

----------------------------------------------------------------- FPGA board I/O
function Runner:FpgaStep(dt: number)
	local f = self.fpga
	if not f or not f.running or f.error then return end
	local sim = f.sim
	local sigs = f.design.signals
	local io = self.fpgaIO
	if sigs.sw then sim:Set("sw", io.sw) end
	if sigs.btn then sim:Set("btn", io.btn) end
	if sigs.io_in then
		local v = 0
		for i = 0, 15 do
			if self:PinVolts("IO" .. i) > 1.65 then
				v += 2 ^ i
			end
		end
		sim:Set("io_in", v)
	end
	local cycles = math.clamp(math.floor(io.clockHz * dt + (f.carry or 0)), 0, 400)
	f.carry = (io.clockHz * dt + (f.carry or 0)) - cycles
	local ok, err
	if sigs.clk and cycles > 0 then
		ok, err = sim:Clock("clk", cycles)
	else
		ok, err = sim:Advance(1)
	end
	if not ok then
		f.error = err
		return
	end
	io.led = sigs.led and sim:Get("led") or 0
	io.seg = sigs.seg and sim:Get("seg") or 0
	io.an = sigs.an and sim:Get("an") or 0
	if sigs.io_out then
		local out = sim:Get("io_out")
		local oe = sigs.io_oe and sim:Get("io_oe") or 0xFFFF
		for i = 0, 15 do
			if bit32.extract(oe, i, 1) == 1 then
				self:Drive("IO" .. i, { mode = "out", level = bit32.extract(out, i, 1) == 1 })
			else
				self:Drive("IO" .. i, nil)
			end
		end
	end
end

----------------------------------------------------------------- scope / logic analyzer
function Runner:SetProbes(points: { string })
	self.scope.channels = {}
	for i = 1, math.min(#points, 4) do
		self.scope.channels[i] = points[i]
	end
	self.scope.samples = {}
end

function Runner:SampleProbes()
	local sc = self.scope
	if #sc.channels == 0 then return end
	local row = { t = self.time }
	for i, p in ipairs(sc.channels) do
		row[i] = self.solver:VoltageAt(p) or 0
	end
	table.insert(sc.samples, row)
	if #sc.samples > SCOPE_SAMPLES then table.remove(sc.samples, 1) end
end

----------------------------------------------------------------- main loop
function Runner:Tick(dt: number)
	if not self.running then return end
	local substeps = Config.Simulation.Substeps
	local sdt = dt / substeps
	for _ = 1, substeps do
		-- the program sees the circuit as solved at the end of the previous substep;
		-- its pin changes take effect in this substep's solve
		if self.rt then self.rt:Tick(self.time, sdt) end
		if self.fpga then self:FpgaStep(sdt) end
		self.solver:Step(sdt)
		self.time += sdt
		self:SampleProbes()
	end
	for id, t in pairs(self.tones) do
		if t.untilT and self.time > t.untilT then self.tones[id] = nil end
	end
end

-- Snapshot of everything the UI or a mission check needs.
function Runner:Snapshot()
	local comps = {}
	for id in pairs(self.circuit.comps) do
		comps[id] = self.solver:State(id)
	end
	return {
		time = self.time,
		comps = comps,
		psu = self.solver:State("PSU"),
		servos = self.servos,
		tones = self.tones,
		lcd = self.lcd,
		oled = self.oled,
		fpga = self.fpgaIO,
	}
end

return Runner
