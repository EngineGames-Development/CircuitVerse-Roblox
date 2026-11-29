-- CircuitVerse HardwareAPI: the documented hardware interface exposed to CLite (Arduino-style) and
-- PyLite (Pi-style) programs. Every function here goes through the `hal` object supplied by the
-- BenchRunner, which talks to the circuit simulator. Programs cannot reach anything else.
local Runtime = require(script.Parent.Parent.Languages.Runtime)

local API = {}

local toNum = Runtime.ToNum
local rtError = Runtime.Error

API.CConstants = {
	HIGH = 1,
	LOW = 0,
	INPUT = 0,
	OUTPUT = 1,
	INPUT_PULLUP = 2,
	LED_BUILTIN = 13,
	A0 = 14,
	A1 = 15,
	A2 = 16,
	A3 = 17,
	A4 = 18,
	A5 = 19,
	PI = math.pi,
	HALF_PI = math.pi / 2,
	TWO_PI = math.pi * 2,
	DEC = 10,
	HEX = 16,
	BIN = 2,
}

local function mathNatives(n)
	n.abs = function(_rt, a, _nodes, line)
		return math.abs(toNum(a[1], line))
	end
	n.fabs = n.abs
	n.min = function(_rt, a, _nodes, line)
		return math.min(toNum(a[1], line), toNum(a[2], line))
	end
	n.max = function(_rt, a, _nodes, line)
		return math.max(toNum(a[1], line), toNum(a[2], line))
	end
	n.pow = function(_rt, a, _nodes, line)
		return toNum(a[1], line) ^ toNum(a[2], line)
	end
	n.sqrt = function(_rt, a, _nodes, line)
		local v = toNum(a[1], line)
		if v < 0 then return 0 / 0 end
		return math.sqrt(v)
	end
	for _, f in ipairs({ "sin", "cos", "tan", "asin", "acos", "atan", "exp", "floor", "ceil" }) do
		n[f] = function(_rt, a, _nodes, line)
			return (math :: any)[f](toNum(a[1], line))
		end
	end
	n.atan2 = function(_rt, a, _nodes, line)
		return math.atan2(toNum(a[1], line), toNum(a[2], line))
	end
	n.log = function(_rt, a, _nodes, line)
		return math.log(toNum(a[1], line))
	end
	n.log10 = function(_rt, a, _nodes, line)
		return math.log10(toNum(a[1], line))
	end
	n.round = function(_rt, a, _nodes, line)
		return math.round(toNum(a[1], line))
	end
	n.radians = function(_rt, a, _nodes, line)
		return math.rad(toNum(a[1], line))
	end
	n.degrees = function(_rt, a, _nodes, line)
		return math.deg(toNum(a[1], line))
	end
end

-- Arduino-style natives for CLite boards.
function API.BuildC(hal)
	local n = {}
	mathNatives(n)
	local rng = Random.new(1)
	n.pinMode = function(_rt, a, _nodes, line)
		hal.pinMode(toNum(a[1], line), toNum(a[2], line), line)
	end
	n.digitalWrite = function(_rt, a, _nodes, line)
		hal.digitalWrite(toNum(a[1], line), Runtime.Truthy(a[2]), line)
	end
	n.digitalRead = function(_rt, a, _nodes, line)
		return hal.digitalRead(toNum(a[1], line), line) and 1 or 0
	end
	n.analogRead = function(_rt, a, _nodes, line)
		return hal.analogRead(toNum(a[1], line), line)
	end
	n.analogWrite = function(_rt, a, _nodes, line)
		hal.analogWrite(toNum(a[1], line), math.clamp(toNum(a[2], line), 0, 255), line)
	end
	n.analogReadResolution = function(_rt, a, _nodes, line)
		hal.setAdcBits(toNum(a[1], line))
	end
	n.delay = function(rt, a, _nodes, line)
		rt:Sleep(math.max(0, toNum(a[1], line)) / 1000)
	end
	n.delayMicroseconds = function(rt, a, _nodes, line)
		rt:Sleep(math.max(0, toNum(a[1], line)) / 1e6)
	end
	n.millis = function(rt)
		return math.floor(rt.clock * 1000)
	end
	n.micros = function(rt)
		return math.floor(rt.clock * 1e6)
	end
	n.map = function(_rt, a, _nodes, line)
		local x, il, ih, ol, oh = toNum(a[1], line), toNum(a[2], line), toNum(a[3], line), toNum(a[4], line), toNum(a[5], line)
		if ih == il then rtError(line, "map(): input range is zero") end
		local v = (x - il) * (oh - ol) / (ih - il) + ol
		return v >= 0 and math.floor(v) or math.ceil(v)
	end
	n.constrain = function(_rt, a, _nodes, line)
		return math.clamp(toNum(a[1], line), toNum(a[2], line), math.max(toNum(a[2], line), toNum(a[3], line)))
	end
	n.random = function(_rt, a, _nodes, line)
		if #a == 1 then return rng:NextInteger(0, math.max(0, toNum(a[1], line) - 1)) end
		return rng:NextInteger(toNum(a[1], line), math.max(toNum(a[1], line), toNum(a[2], line) - 1))
	end
	n.randomSeed = function(_rt, a, _nodes, line)
		rng = Random.new(toNum(a[1], line))
	end
	n.tone = function(_rt, a, _nodes, line)
		hal.tone(toNum(a[1], line), toNum(a[2], line), a[3] and toNum(a[3], line) or nil, line)
	end
	n.noTone = function(_rt, a, _nodes, line)
		hal.tone(toNum(a[1], line), 0, nil, line)
	end
	n.pulseIn = function(rt, a, _nodes, line)
		-- like the real function, pulseIn blocks the CPU while it times the pulse
		-- level defaults to HIGH when omitted (Arduino requires it; be lenient)
		local level = a[2] == nil or Runtime.Truthy(a[2])
		local us = hal.pulseIn(toNum(a[1], line), level, line)
		rt:Sleep((us > 0 and us or 1000) / 1e6)
		return us
	end
	n.servoWrite = function(_rt, a, _nodes, line)
		hal.servoWrite(toNum(a[1], line), math.clamp(toNum(a[2], line), 0, 180), line)
	end
	n.String = function(rt, a, nodes, line)
		if a[2] ~= nil and typeof(a[1]) == "number" then
			local base = toNum(a[2], line)
			if base == 16 then return string.format("%X", a[1]) end
			if base == 2 then
				local v, bits = math.floor(a[1]), {}
				if v == 0 then return "0" end
				while v > 0 do
					table.insert(bits, 1, tostring(v % 2))
					v //= 2
				end
				return table.concat(bits)
			end
			if nodes[1] and nodes[1].float then return string.format("%." .. base .. "f", a[1]) end
		end
		return rt:ToStr(a[1], nodes[1] and nodes[1].float)
	end
	n.float = function(_rt, a, _nodes, line)
		return toNum(a[1], line)
	end
	n.int = function(rt, a, _nodes, line)
		return rt:Coerce("int", a[1], line)
	end
	n.bitRead = function(_rt, a, _nodes, line)
		return bit32.extract(toNum(a[1], line) % 2 ^ 32, toNum(a[2], line), 1)
	end
	n.bitSet = function(_rt, a, _nodes, line)
		return bit32.bor(toNum(a[1], line) % 2 ^ 32, bit32.lshift(1, toNum(a[2], line)))
	end
	n.bitClear = function(_rt, a, _nodes, line)
		return bit32.band(toNum(a[1], line) % 2 ^ 32, bit32.bnot(bit32.lshift(1, toNum(a[2], line))))
	end
	n.sizeof = function(_rt, a)
		local v = a[1]
		return (typeof(v) == "table" and v.n) or 4
	end
	-- Serial
	local function serialText(rt, a, nodes)
		local v = a[1]
		if a[2] ~= nil and typeof(v) == "number" then
			local fmt = toNum(a[2])
			if fmt == 16 then return string.format("%X", v) end
			if fmt == 2 then
				local x, bits = math.floor(v), {}
				if x == 0 then return "0" end
				while x > 0 do
					table.insert(bits, 1, tostring(x % 2))
					x //= 2
				end
				return table.concat(bits)
			end
			if nodes[1] and nodes[1].float then return string.format("%." .. fmt .. "f", v) end
		end
		return rt:ToStr(v, nodes[1] and nodes[1].float)
	end
	n["Serial.begin"] = function(_rt, a, _nodes, line)
		hal.serialBegin(toNum(a[1], line))
	end
	n["Serial.print"] = function(rt, a, nodes)
		hal.serialWrite(a[1] == nil and "" or serialText(rt, a, nodes), false)
	end
	n["Serial.println"] = function(rt, a, nodes)
		hal.serialWrite(a[1] == nil and "" or serialText(rt, a, nodes), true)
	end
	n["Serial.available"] = function()
		return hal.serialAvailable()
	end
	n["Serial.read"] = function()
		return hal.serialRead()
	end
	n["Serial.readString"] = function()
		return hal.serialReadLine()
	end
	n["Serial.readStringUntil"] = function()
		return hal.serialReadLine()
	end
	n["Serial.parseInt"] = function()
		return math.floor(tonumber(string.match(hal.serialReadLine(), "%-?%d+")) or 0)
	end
	n["Serial.parseFloat"] = function()
		return tonumber(string.match(hal.serialReadLine(), "%-?[%d%.]+")) or 0
	end
	-- I2C peripherals (resolved by bus wiring in the circuit)
	local function bus(kind, line)
		local dev = hal.bus(kind)
		if not dev then rtError(line, kind .. ": no powered " .. kind .. " module found on the I2C bus (check VCC, GND, SDA and SCL)") end
		return dev
	end
	for _, f in ipairs({ "ax", "ay", "az", "gx", "gy", "gz" }) do
		n["imu." .. f] = function(_rt, _a, _nodes, line)
			return bus("imu", line).read(f)
		end
	end
	n["imu.begin"] = function(_rt, _a, _nodes, _line)
		return hal.bus("imu") ~= nil
	end
	for _, f in ipairs({ "temperature", "humidity", "pressure" }) do
		n["env." .. f] = function(_rt, _a, _nodes, line)
			return bus("env", line).read(f)
		end
	end
	n["env.begin"] = function()
		return hal.bus("env") ~= nil
	end
	n["lcd.begin"] = function(_rt, _a, _nodes, line)
		bus("lcd", line).clear()
	end
	n["lcd.init"] = n["lcd.begin"]
	n["lcd.backlight"] = function(_rt, _a, _nodes, line)
		bus("lcd", line).backlight(true)
	end
	n["lcd.clear"] = function(_rt, _a, _nodes, line)
		bus("lcd", line).clear()
	end
	n["lcd.setCursor"] = function(_rt, a, _nodes, line)
		bus("lcd", line).setCursor(toNum(a[1], line), toNum(a[2], line))
	end
	n["lcd.print"] = function(rt, a, nodes, line)
		bus("lcd", line).print(rt:ToStr(a[1], nodes[1] and nodes[1].float))
	end
	n["oled.begin"] = function(_rt, _a, _nodes, line)
		bus("oled", line).clear()
	end
	n["oled.clear"] = function(_rt, _a, _nodes, line)
		bus("oled", line).clear()
	end
	n["oled.text"] = function(rt, a, nodes, line)
		bus("oled", line).text(toNum(a[1], line), toNum(a[2], line), rt:ToStr(a[3], nodes[3] and nodes[3].float))
	end
	n["oled.pixel"] = function(_rt, a, _nodes, line)
		bus("oled", line).pixel(toNum(a[1], line), toNum(a[2], line))
	end
	n["oled.rect"] = function(_rt, a, _nodes, line)
		bus("oled", line).rect(toNum(a[1], line), toNum(a[2], line), toNum(a[3], line), toNum(a[4], line))
	end
	n["oled.show"] = function(_rt, _a, _nodes, line)
		bus("oled", line).show()
	end
	-- Simulated Wi-Fi (Volta S3 only): messages between benches through the server
	n["wifi.send"] = function(rt, a, _nodes, line)
		hal.netSend(rt:ToStr(a[1]), rt:ToStr(a[2]), line)
	end
	n["wifi.available"] = function(rt, a, _nodes, _line)
		return hal.netAvailable(rt:ToStr(a[1]))
	end
	n["wifi.read"] = function(rt, a, _nodes, _line)
		return hal.netRead(rt:ToStr(a[1]))
	end
	return n
end

-- PyLite builtins and modules for the Volta Pi.
function API.BuildPy(hal, fs)
	local n = {}
	local rng = Random.new(7)
	n.print = function(rt, a)
		local parts = {}
		for i, v in ipairs(a) do
			parts[i] = rt:ToStr(v)
		end
		hal.serialWrite(table.concat(parts, " "), true)
	end
	n.input = function(rt, a)
		if a[1] then hal.serialWrite(rt:ToStr(a[1]), false) end
		while hal.serialAvailable() == 0 do
			rt:Sleep(0.05)
		end
		return hal.serialReadLine()
	end
	n.range = function(_rt, a, _nodes, line)
		local s, e, st = 0, 0, 1
		if #a == 1 then
			e = toNum(a[1], line)
		elseif #a >= 2 then
			s, e = toNum(a[1], line), toNum(a[2], line)
		end
		if #a >= 3 then st = toNum(a[3], line) end
		if st == 0 then rtError(line, "range() step must not be zero") end
		return { __k = "range", start = s, stop = e, step = st }
	end
	n.len = function(_rt, a, _nodes, line)
		local v = a[1]
		if typeof(v) == "string" then return #v end
		if typeof(v) == "table" and v.__k == "list" then return v.n end
		if typeof(v) == "table" and v.__k == "dict" then return #v.keys end
		if typeof(v) == "table" and v.__k == "range" then return math.max(0, math.ceil((v.stop - v.start) / v.step)) end
		rtError(line, "object has no len()")
	end
	n.str = function(rt, a)
		return rt:ToStr(a[1])
	end
	n.int = function(_rt, a, _nodes, line)
		local v = a[1]
		if typeof(v) == "string" then
			local x = tonumber(v)
			if not x then rtError(line, "ValueError: invalid literal for int(): '" .. v .. "'") end
			v = x
		end
		local x = toNum(v, line)
		return x >= 0 and math.floor(x) or math.ceil(x)
	end
	n.float = function(_rt, a, _nodes, line)
		local v = a[1]
		if typeof(v) == "string" then
			local x = tonumber(v)
			if not x then rtError(line, "ValueError: could not convert string to float: '" .. v .. "'") end
			return x
		end
		return toNum(v, line)
	end
	n.bool = function(_rt, a)
		return Runtime.Truthy(a[1])
	end
	n.abs = function(_rt, a, _nodes, line)
		return math.abs(toNum(a[1], line))
	end
	n.round = function(_rt, a, _nodes, line)
		local d = a[2] and toNum(a[2], line) or 0
		local m = 10 ^ d
		return math.round(toNum(a[1], line) * m) / m
	end
	local function iterValues(v, line)
		if typeof(v) == "table" and v.__k == "list" then
			local out = {}
			for i = 1, v.n do
				out[i] = v[i]
			end
			return out
		end
		if #v == 0 then rtError(line, "expected a list") end
		return v
	end
	n.min = function(_rt, a, _nodes, line)
		local vals = #a == 1 and iterValues(a[1], line) or a
		local m = nil
		for _, v in ipairs(vals) do
			if m == nil or v < m then m = v end
		end
		return m
	end
	n.max = function(_rt, a, _nodes, line)
		local vals = #a == 1 and iterValues(a[1], line) or a
		local m = nil
		for _, v in ipairs(vals) do
			if m == nil or v > m then m = v end
		end
		return m
	end
	n.sum = function(_rt, a, _nodes, line)
		local s = 0
		for _, v in ipairs(iterValues(a[1], line)) do
			s += toNum(v, line)
		end
		return s
	end
	n.sorted = function(rt, a, _nodes, line)
		local vals = iterValues(a[1], line)
		table.sort(vals, function(x, y)
			return x < y
		end)
		return Runtime.NewList(rt, vals)
	end
	n.list = function(rt, a, _nodes, line)
		local v = a[1]
		if v == nil then return Runtime.NewList(rt, {}) end
		if typeof(v) == "table" and v.__k == "range" then
			local out, i = {}, v.start
			while (v.step > 0 and i < v.stop) or (v.step < 0 and i > v.stop) do
				table.insert(out, i)
				i += v.step
				if #out > 4096 then rtError(line, "List too long") end
			end
			return Runtime.NewList(rt, out)
		end
		return Runtime.NewList(rt, iterValues(v, line))
	end
	n.enumerate = function(rt, a, _nodes, line)
		local out = {}
		for i, v in ipairs(iterValues(a[1], line)) do
			out[i] = Runtime.NewList(rt, { i - 1, v })
		end
		return Runtime.NewList(rt, out)
	end
	n.type = function(_rt, a)
		local v = a[1]
		local t = typeof(v)
		if t == "number" then return (v == math.floor(v)) and "int" or "float" end
		if t == "string" then return "str" end
		if t == "boolean" then return "bool" end
		if t == "table" then return v.__k or "object" end
		return "NoneType"
	end
	local modules = {}
	modules.gpio = {
		OUT = 1,
		IN = 0,
		PULL_UP = 2,
		HIGH = 1,
		LOW = 0,
		setup = function(_rt, a, _nodes, line)
			hal.pinMode(toNum(a[1], line), toNum(a[2], line), line)
		end,
		output = function(_rt, a, _nodes, line)
			hal.digitalWrite(toNum(a[1], line), Runtime.Truthy(a[2]), line)
		end,
		input = function(_rt, a, _nodes, line)
			return hal.digitalRead(toNum(a[1], line), line) and 1 or 0
		end,
		pwm = function(_rt, a, _nodes, line)
			hal.analogWrite(toNum(a[1], line), math.clamp(toNum(a[2], line), 0, 100) * 2.55, line)
		end,
		cleanup = function(_rt)
			hal.resetPins()
		end,
	}
	modules.time = {
		sleep = function(rt, a, _nodes, line)
			rt:Sleep(math.max(0, toNum(a[1], line)))
		end,
		time = function(rt)
			return rt.clock
		end,
		monotonic = function(rt)
			return rt.clock
		end,
	}
	modules.random = {
		randint = function(_rt, a, _nodes, line)
			return rng:NextInteger(toNum(a[1], line), math.max(toNum(a[1], line), toNum(a[2], line)))
		end,
		random = function()
			return rng:NextNumber()
		end,
	}
	modules.math = {
		pi = math.pi,
		e = math.exp(1),
		sqrt = function(_rt, a, _nodes, line)
			return math.sqrt(toNum(a[1], line))
		end,
		sin = function(_rt, a, _nodes, line)
			return math.sin(toNum(a[1], line))
		end,
		cos = function(_rt, a, _nodes, line)
			return math.cos(toNum(a[1], line))
		end,
		floor = function(_rt, a, _nodes, line)
			return math.floor(toNum(a[1], line))
		end,
		ceil = function(_rt, a, _nodes, line)
			return math.ceil(toNum(a[1], line))
		end,
		log = function(_rt, a, _nodes, line)
			return math.log(toNum(a[1], line))
		end,
	}
	local function bus(kind, line)
		local dev = hal.bus(kind)
		if not dev then rtError(line, "OSError: no " .. kind .. " device on the I2C bus (GPIO2 = SDA, GPIO3 = SCL)") end
		return dev
	end
	modules.imu = {}
	for _, f in ipairs({ "ax", "ay", "az", "gx", "gy", "gz" }) do
		modules.imu[f] = function(_rt, _a, _nodes, line)
			return bus("imu", line).read(f)
		end
	end
	modules.env = {}
	for _, f in ipairs({ "temperature", "humidity", "pressure" }) do
		modules.env[f] = function(_rt, _a, _nodes, line)
			return bus("env", line).read(f)
		end
	end
	modules.lcd = {
		clear = function(_rt, _a, _nodes, line)
			bus("lcd", line).clear()
		end,
		cursor = function(_rt, a, _nodes, line)
			bus("lcd", line).setCursor(toNum(a[1], line), toNum(a[2], line))
		end,
		write = function(rt, a, _nodes, line)
			bus("lcd", line).print(rt:ToStr(a[1]))
		end,
	}
	modules.oled = {
		clear = function(_rt, _a, _nodes, line)
			bus("oled", line).clear()
		end,
		text = function(rt, a, _nodes, line)
			bus("oled", line).text(toNum(a[1], line), toNum(a[2], line), rt:ToStr(a[3]))
		end,
		pixel = function(_rt, a, _nodes, line)
			bus("oled", line).pixel(toNum(a[1], line), toNum(a[2], line))
		end,
		rect = function(_rt, a, _nodes, line)
			bus("oled", line).rect(toNum(a[1], line), toNum(a[2], line), toNum(a[3], line), toNum(a[4], line))
		end,
		show = function(_rt, _a, _nodes, line)
			bus("oled", line).show()
		end,
	}
	if fs then
		modules.fs = {
			read = function(rt, a, _nodes, line)
				local ok, res = fs:Read(rt:ToStr(a[1]))
				if not ok then rtError(line, "FileNotFoundError: " .. res) end
				return res
			end,
			write = function(rt, a, _nodes, line)
				local ok, err = fs:Write(rt:ToStr(a[1]), rt:ToStr(a[2]), false)
				if not ok then rtError(line, "OSError: " .. err) end
			end,
			append = function(rt, a, _nodes, line)
				local ok, err = fs:Write(rt:ToStr(a[1]), rt:ToStr(a[2]), true)
				if not ok then rtError(line, "OSError: " .. err) end
			end,
			exists = function(rt, a)
				return fs:Exists(rt:ToStr(a[1]))
			end,
			listdir = function(rt, a, _nodes, line)
				local ok, res = fs:List(a[1] and rt:ToStr(a[1]) or ".")
				if not ok then rtError(line, "FileNotFoundError: " .. res) end
				return Runtime.NewList(rt, res)
			end,
		}
	end
	modules.net = {
		send = function(rt, a, _nodes, line)
			hal.netSend(rt:ToStr(a[1]), rt:ToStr(a[2]), line)
		end,
		available = function(rt, a)
			return hal.netAvailable(rt:ToStr(a[1]))
		end,
		recv = function(rt, a)
			return hal.netRead(rt:ToStr(a[1]))
		end,
	}
	return n, modules
end

-- Documentation shown in the IDE's docs panel (kept next to the implementation on purpose).
API.Docs = {
	clite = {
		{ "pinMode(pin, mode)", "Set a pin to INPUT, OUTPUT or INPUT_PULLUP." },
		{ "digitalWrite(pin, HIGH|LOW)", "Drive an output pin to the board's logic voltage or 0 V." },
		{ "digitalRead(pin)", "Returns HIGH (1) if the pin is above half the logic voltage." },
		{ "analogRead(pin)", "Reads A0–A5 (Uno, 10-bit 0–1023) or IO32–IO35 (S3, 12-bit)." },
		{ "analogWrite(pin, 0..255)", "PWM output. Uno: pins 3, 5, 6, 9, 10, 11. Simulated as its average voltage." },
		{ "delay(ms) / delayMicroseconds(us)", "Pause the program; the circuit keeps running." },
		{ "millis() / micros()", "Virtual time since the program started." },
		{ "Serial.begin/print/println/available/read/parseInt", "Serial monitor I/O." },
		{ "tone(pin, hz[, ms]) / noTone(pin)", "Square wave for a buzzer on that pin." },
		{ "pulseIn(pin, HIGH)", "Measures an echo pulse in µs (ultrasonic sensor)." },
		{ "servoWrite(pin, angle)", "Moves a servo whose SIG wire is on that pin." },
		{ "lcd.setCursor(c, r) / lcd.print(x) / lcd.clear()", "16×2 I²C LCD." },
		{ "oled.clear() / oled.text(x, y, s) / oled.pixel(x, y) / oled.rect(x, y, w, h) / oled.show()", "128×64 I²C OLED." },
		{ "imu.ax() … imu.gz(), env.temperature() / humidity() / pressure()", "I²C sensor modules." },
		{ "wifi.send(channel, msg) / wifi.available(ch) / wifi.read(ch)", "Simulated Wi-Fi (Volta S3)." },
		{ "map, constrain, min, max, abs, pow, sqrt, sin, cos, random, randomSeed", "Arduino-style helpers." },
	},
	pylite = {
		{ "import gpio, time", "Built-in modules: gpio, time, math, random, imu, env, lcd, oled, fs, net." },
		{ "gpio.setup(pin, gpio.OUT|gpio.IN|gpio.PULL_UP)", "Configure a BCM-numbered GPIO." },
		{ "gpio.output(pin, 1|0) / gpio.input(pin)", "Digital I/O at 3.3 V logic." },
		{ "gpio.pwm(pin, duty_percent)", "Software PWM, 0–100 %." },
		{ "time.sleep(seconds) / time.time()", "Virtual time." },
		{ "fs.read/write/append/exists/listdir", "Files on the Pi's virtual filesystem." },
		{ "net.send(channel, text) / net.available(ch) / net.recv(ch)", "Simulated networking between benches." },
		{ "print(...) / input(prompt)", "Terminal I/O." },
	},
}

return API
