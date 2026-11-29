-- CircuitVerse Blocks: a beginner block language that compiles to CLite (Uno / S3 boards) or PyLite (Volta Pi).
--
-- A program is { setup = { block, ... }, loop = { block, ... } }. A block is { t = type, f = { field = value },
-- body = { ... }, alt = { ... } } (body / alt only for container blocks). Blocks never run on their own: the client
-- turns them into program text (Blocks.Generate) and that text is what is uploaded / run, stored on the bench and
-- verified by the server like any typed program. The block program rides along in the code as a comment line
-- (`// @blocks {json}` or `# @blocks {json}`) so the editor can reopen it; Blocks.FromCode reads it back and treats
-- it as untrusted.
--
-- Targets: "clite" (setup() + loop()) and "pylite" (statements, then `while True:`). A block type takes part in
-- PyLite only when it has a `py` entry, which can override field ranges / options and map values.
local HttpService = game:GetService("HttpService")

local Blocks = {}

Blocks.MaxBlocks = 80
Blocks.MaxDepth = 4
Blocks.Markers = { clite = "// @blocks ", pylite = "# @blocks " }
Blocks.Marker = Blocks.Markers.clite

local PIN = { kind = "pin", min = 0, max = 19, default = 13 }
local LEVEL = { kind = "enum", options = { "HIGH", "LOW" }, default = "HIGH" }
local PI_PIN = { min = 2, max = 27, default = 17 }
local ONE_ZERO = { HIGH = "1", LOW = "0" }

-- label: text with {field} slots, shown in the editor. code: CLite with the same slots. py: PyLite version.
Blocks.Types = {
	pinMode = {
		category = "Pins",
		label = "set pin {pin} as {mode}",
		fields = { pin = PIN, mode = { kind = "enum", options = { "OUTPUT", "INPUT", "INPUT_PULLUP" }, default = "OUTPUT" } },
		code = "pinMode({pin}, {mode});",
		py = {
			fields = { pin = PI_PIN, mode = { options = { "OUT", "IN", "PULL_UP" }, default = "OUT" } },
			code = "gpio.setup({pin}, gpio.{mode})",
		},
		color = Color3.fromRGB(56, 189, 248),
	},
	write = {
		category = "Pins",
		label = "turn pin {pin} {level}",
		fields = { pin = PIN, level = LEVEL },
		code = "digitalWrite({pin}, {level});",
		py = { fields = { pin = PI_PIN }, values = { level = ONE_ZERO }, code = "gpio.output({pin}, {level})" },
		color = Color3.fromRGB(56, 189, 248),
	},
	brightness = {
		category = "Pins",
		label = "set pin {pin} brightness {value}",
		fields = { pin = { kind = "pin", min = 0, max = 19, default = 9 }, value = { kind = "number", min = 0, max = 255, default = 128 } },
		code = "analogWrite({pin}, {value});",
		py = {
			fields = { pin = { min = 2, max = 27, default = 18 } },
			-- the Pi's software PWM takes a percentage
			computed = function(f)
				return { pct = math.floor(f.value / 255 * 100 + 0.5) }
			end,
			code = "gpio.pwm({pin}, {pct})",
		},
		color = Color3.fromRGB(56, 189, 248),
	},
	wait = {
		category = "Time",
		label = "wait {ms} ms",
		fields = { ms = { kind = "number", min = 0, max = 60000, default = 500 } },
		code = "delay({ms});",
		py = {
			computed = function(f)
				return { sec = tostring(f.ms / 1000) }
			end,
			code = "time.sleep({sec})",
		},
		color = Color3.fromRGB(250, 204, 21),
	},
	beep = {
		category = "Sound",
		label = "beep pin {pin} at {hz} Hz for {ms} ms",
		fields = {
			pin = { kind = "pin", min = 0, max = 19, default = 8 },
			hz = { kind = "number", min = 31, max = 8000, default = 440 },
			ms = { kind = "number", min = 1, max = 10000, default = 200 },
		},
		code = "tone({pin}, {hz}, {ms});",
		color = Color3.fromRGB(244, 114, 182),
	},
	print = {
		category = "Output",
		label = "print {text}",
		fields = { text = { kind = "text", max = 40, default = "hello" } },
		code = 'Serial.println("{text}");',
		py = { code = 'print("{text}")' },
		color = Color3.fromRGB(167, 139, 250),
	},
	ifPin = {
		category = "Logic",
		label = "if pin {pin} is {level}",
		fields = { pin = { kind = "pin", min = 0, max = 19, default = 2 }, level = { kind = "enum", options = { "LOW", "HIGH" }, default = "LOW" } },
		container = true,
		elseBranch = true,
		code = "if (digitalRead({pin}) == {level}) {",
		py = { fields = { pin = { min = 2, max = 27, default = 27 } }, values = { level = ONE_ZERO }, code = "if gpio.input({pin}) == {level}:" },
		color = Color3.fromRGB(251, 146, 60),
	},
	ifAnalog = {
		category = "Logic",
		label = "if analog pin A{apin} is above {value}",
		fields = { apin = { kind = "number", min = 0, max = 5, default = 0 }, value = { kind = "number", min = 0, max = 1023, default = 512 } },
		container = true,
		elseBranch = true,
		code = "if (analogRead(A{apin}) > {value}) {",
		color = Color3.fromRGB(251, 146, 60),
	},
	["repeat"] = {
		category = "Logic",
		label = "repeat {n} times",
		fields = { n = { kind = "number", min = 1, max = 100, default = 3 } },
		container = true,
		code = "for (int {var} = 0; {var} < {n}; {var}++) {",
		py = { code = "for {var} in range({n}):" },
		color = Color3.fromRGB(251, 146, 60),
	},
}
Blocks.Categories = { "Pins", "Time", "Logic", "Sound", "Output" }

local function targetOf(target: string?): string
	return target == "pylite" and "pylite" or "clite"
end

-- does a block type exist on a target?
function Blocks.Available(t: string, target: string?): boolean
	local def = Blocks.Types[t]
	if not def then return false end
	return targetOf(target) == "clite" or def.py ~= nil
end

-- a field's spec on a target (PyLite overrides merged over the base)
function Blocks.Field(def, name: string, target: string?)
	local base = def.fields[name]
	local over = targetOf(target) == "pylite" and def.py and def.py.fields and def.py.fields[name]
	if not over then return base end
	local spec = table.clone(base)
	for k, v in pairs(over) do
		spec[k] = v
	end
	return spec
end

function Blocks.New()
	return { setup = {}, loop = {} }
end

-- a fresh block of a type with default field values
function Blocks.Make(t: string, target: string?)
	local def = Blocks.Types[t]
	if not def or not Blocks.Available(t, target) then return nil end
	local f = {}
	for name in pairs(def.fields) do
		f[name] = Blocks.Field(def, name, target).default
	end
	local b = { t = t, f = f }
	if def.container then
		b.body = {}
		if def.elseBranch then b.alt = {} end
	end
	return b
end

-- clean a field value against its spec (numbers clamped and whole, enums from the list, text restricted)
function Blocks.CleanField(spec, v)
	if spec.kind == "pin" or spec.kind == "number" then
		local n = tonumber(v)
		if not n or n ~= n then return spec.default end
		return math.clamp(math.floor(n + 0.5), spec.min, spec.max)
	elseif spec.kind == "enum" then
		return table.find(spec.options, v) and v or spec.default
	elseif spec.kind == "text" then
		if typeof(v) ~= "string" then return spec.default end
		-- printable text only, no quotes or backslashes (it goes inside a string literal)
		local s = string.gsub(v, "[^%w%s%.,:;!%?%-%+%*/=%%#%(%)]", "")
		s = string.gsub(s, "[\r\n\t]", " ")
		return string.sub(s, 1, spec.max)
	end
	return spec.default
end

local function cleanList(list, depth: number, budget, target: string)
	local out = {}
	if typeof(list) ~= "table" then return out end
	for _, raw in ipairs(list) do
		if budget.n >= Blocks.MaxBlocks then break end
		if typeof(raw) == "table" and typeof(raw.t) == "string" and Blocks.Available(raw.t, target) then
			local def = Blocks.Types[raw.t]
			if not def.container or depth < Blocks.MaxDepth then
				budget.n += 1
				local b = { t = raw.t, f = {} }
				local f = typeof(raw.f) == "table" and raw.f or {}
				for name in pairs(def.fields) do
					b.f[name] = Blocks.CleanField(Blocks.Field(def, name, target), f[name])
				end
				if def.container then
					b.body = cleanList(raw.body, depth + 1, budget, target)
					if def.elseBranch then b.alt = cleanList(raw.alt, depth + 1, budget, target) end
				end
				table.insert(out, b)
			end
		end
	end
	return out
end

-- rebuild a program from untrusted data, keeping only what exists on the target
function Blocks.Clean(data, target: string?)
	local budget = { n = 0 }
	target = targetOf(target)
	if typeof(data) ~= "table" then return Blocks.New() end
	return { setup = cleanList(data.setup, 1, budget, target), loop = cleanList(data.loop, 1, budget, target) }
end

function Blocks.Count(prog): number
	local n = 0
	local function walk(list)
		for _, b in ipairs(list or {}) do
			n += 1
			walk(b.body)
			walk(b.alt)
		end
	end
	walk(prog.setup)
	walk(prog.loop)
	return n
end

local function fill(template: string, f, extra)
	return (string.gsub(template, "{(%w+)}", function(k)
		local v = extra and extra[k]
		if v == nil then v = f[k] end
		return tostring(v)
	end))
end

local function uses(prog, t: string): boolean
	local found = false
	local function walk(list)
		for _, b in ipairs(list or {}) do
			if b.t == t then found = true end
			walk(b.body)
			walk(b.alt)
		end
	end
	walk(prog.setup)
	walk(prog.loop)
	return found
end

local function emitC(list, depth: number, lines)
	local pad = string.rep("  ", depth)
	for _, b in ipairs(list) do
		local def = Blocks.Types[b.t]
		if def.container then
			table.insert(lines, pad .. fill(def.code, b.f, { var = "i" .. depth }))
			emitC(b.body or {}, depth + 1, lines)
			if def.elseBranch and b.alt and #b.alt > 0 then
				table.insert(lines, pad .. "} else {")
				emitC(b.alt, depth + 1, lines)
			end
			table.insert(lines, pad .. "}")
		else
			table.insert(lines, pad .. fill(def.code, b.f))
		end
	end
end

-- PyLite slots: mapped enum values (HIGH -> 1) and computed values (ms -> seconds)
local function pyExtra(def, f, depth: number)
	local extra = { var = "i" .. depth }
	for name, map in pairs(def.py.values or {}) do
		extra[name] = map[f[name]]
	end
	if def.py.computed then
		for k, v in pairs(def.py.computed(f)) do
			extra[k] = v
		end
	end
	return extra
end

local function emitPy(list, depth: number, lines)
	local pad = string.rep("    ", depth)
	if #list == 0 then
		table.insert(lines, pad .. "pass")
		return
	end
	for _, b in ipairs(list) do
		local def = Blocks.Types[b.t]
		table.insert(lines, pad .. fill(def.py.code, b.f, pyExtra(def, b.f, depth)))
		if def.container then
			emitPy(b.body or {}, depth + 1, lines)
			if def.elseBranch and b.alt and #b.alt > 0 then
				table.insert(lines, pad .. "else:")
				emitPy(b.alt, depth + 1, lines)
			end
		end
	end
end

-- the CLite program for a block program, with the blocks embedded as a comment so the editor can reopen them
function Blocks.ToCLite(prog): string
	prog = Blocks.Clean(prog, "clite")
	local lines = {
		"// Made with blocks. Edit them in the Blocks tab, or change this code by hand (the blocks are then dropped).",
		Blocks.Markers.clite .. HttpService:JSONEncode(prog),
		"void setup() {",
	}
	if uses(prog, "print") then table.insert(lines, "  Serial.begin(9600);") end
	emitC(prog.setup, 1, lines)
	table.insert(lines, "}")
	table.insert(lines, "")
	table.insert(lines, "void loop() {")
	emitC(prog.loop, 1, lines)
	table.insert(lines, "}")
	return table.concat(lines, "\n") .. "\n"
end

-- the PyLite program: the start blocks, then the forever blocks inside `while True:`
function Blocks.ToPyLite(prog): string
	prog = Blocks.Clean(prog, "pylite")
	local lines = {
		"# Made with blocks. Edit them in the Blocks tab, or change this file by hand (the blocks are then dropped).",
		Blocks.Markers.pylite .. HttpService:JSONEncode(prog),
		"import gpio, time",
		"",
	}
	if #prog.setup > 0 then emitPy(prog.setup, 0, lines) end
	if #prog.loop > 0 then
		table.insert(lines, "while True:")
		emitPy(prog.loop, 1, lines)
	end
	return table.concat(lines, "\n") .. "\n"
end

function Blocks.Generate(prog, target: string?): string
	return targetOf(target) == "pylite" and Blocks.ToPyLite(prog) or Blocks.ToCLite(prog)
end

-- the block program stored in a program text, or nil. Only valid when the code is exactly what the blocks generate
-- (code edited by hand no longer matches its blocks).
function Blocks.FromCode(code: string?, target: string?)
	if typeof(code) ~= "string" then return nil end
	target = targetOf(target)
	local marker = Blocks.Markers[target]
	local escaped = string.gsub(marker, "([%/%@%#])", "%%%1")
	local json = string.match(code, escaped .. "([^\n]*)")
	if not json then return nil end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, json)
	if not ok then return nil end
	local prog = Blocks.Clean(data, target)
	-- compare the code without the marker line (JSON key order isn't guaranteed to round-trip)
	local function body(text: string): string
		return (string.gsub(text, "[^\n]*@blocks [^\n]*\n", ""))
	end
	if body(Blocks.Generate(prog, target)) ~= body(code) then return nil, "edited" end
	return prog
end

return Blocks
