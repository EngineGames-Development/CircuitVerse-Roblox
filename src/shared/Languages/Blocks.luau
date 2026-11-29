-- CircuitVerse Blocks: a beginner block language for the Uno-style boards that compiles to CLite.
--
-- A program is { setup = { block, ... }, loop = { block, ... } }. A block is { t = type, f = { field = value },
-- body = { ... }, alt = { ... } } (body / alt only for container blocks). Blocks never run on their own: the client
-- turns them into CLite text (Blocks.ToCLite) and that text is what is uploaded, stored on the bench and verified by
-- the server like any typed program. The block program rides along in the code as a comment line
-- (`// @blocks {json}`) so the editor can reopen it; Blocks.FromCode reads it back and treats it as untrusted.
local HttpService = game:GetService("HttpService")

local Blocks = {}

Blocks.Marker = "// @blocks "
Blocks.MaxBlocks = 80
Blocks.MaxDepth = 4

local PIN = { kind = "pin", min = 0, max = 19, default = 13 }
local LEVEL = { kind = "enum", options = { "HIGH", "LOW" }, default = "HIGH" }

-- label: text with {field} slots, shown in the editor. code: CLite with the same slots.
Blocks.Types = {
	pinMode = {
		category = "Pins",
		label = "set pin {pin} as {mode}",
		fields = { pin = PIN, mode = { kind = "enum", options = { "OUTPUT", "INPUT", "INPUT_PULLUP" }, default = "OUTPUT" } },
		order = { "pin", "mode" },
		code = "pinMode({pin}, {mode});",
		color = Color3.fromRGB(56, 189, 248),
	},
	write = {
		category = "Pins",
		label = "turn pin {pin} {level}",
		fields = { pin = PIN, level = LEVEL },
		order = { "pin", "level" },
		code = "digitalWrite({pin}, {level});",
		color = Color3.fromRGB(56, 189, 248),
	},
	brightness = {
		category = "Pins",
		label = "set pin {pin} brightness {value}",
		fields = { pin = { kind = "pin", min = 0, max = 19, default = 9 }, value = { kind = "number", min = 0, max = 255, default = 128 } },
		order = { "pin", "value" },
		code = "analogWrite({pin}, {value});",
		color = Color3.fromRGB(56, 189, 248),
	},
	wait = {
		category = "Time",
		label = "wait {ms} ms",
		fields = { ms = { kind = "number", min = 0, max = 60000, default = 500 } },
		order = { "ms" },
		code = "delay({ms});",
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
		order = { "pin", "hz", "ms" },
		code = "tone({pin}, {hz}, {ms});",
		color = Color3.fromRGB(244, 114, 182),
	},
	print = {
		category = "Output",
		label = "print {text}",
		fields = { text = { kind = "text", max = 40, default = "hello" } },
		order = { "text" },
		code = 'Serial.println("{text}");',
		color = Color3.fromRGB(167, 139, 250),
	},
	ifPin = {
		category = "Logic",
		label = "if pin {pin} is {level}",
		fields = { pin = { kind = "pin", min = 0, max = 19, default = 2 }, level = { kind = "enum", options = { "LOW", "HIGH" }, default = "LOW" } },
		order = { "pin", "level" },
		container = true,
		elseBranch = true,
		code = "if (digitalRead({pin}) == {level}) {",
		color = Color3.fromRGB(251, 146, 60),
	},
	ifAnalog = {
		category = "Logic",
		label = "if analog pin A{apin} is above {value}",
		fields = { apin = { kind = "number", min = 0, max = 5, default = 0 }, value = { kind = "number", min = 0, max = 1023, default = 512 } },
		order = { "apin", "value" },
		container = true,
		elseBranch = true,
		code = "if (analogRead(A{apin}) > {value}) {",
		color = Color3.fromRGB(251, 146, 60),
	},
	["repeat"] = {
		category = "Logic",
		label = "repeat {n} times",
		fields = { n = { kind = "number", min = 1, max = 100, default = 3 } },
		order = { "n" },
		container = true,
		code = "for (int {var} = 0; {var} < {n}; {var}++) {",
		color = Color3.fromRGB(251, 146, 60),
	},
}
Blocks.Categories = { "Pins", "Time", "Logic", "Sound", "Output" }

function Blocks.New()
	return { setup = {}, loop = {} }
end

-- a fresh block of a type with default field values
function Blocks.Make(t: string)
	local def = Blocks.Types[t]
	if not def then return nil end
	local f = {}
	for name, spec in pairs(def.fields) do
		f[name] = spec.default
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
		-- printable text only, no quotes or backslashes (it goes inside a CLite string literal)
		local s = string.gsub(v, "[^%w%s%.,:;!%?%-%+%*/=%%#%(%)]", "")
		s = string.gsub(s, "[\r\n\t]", " ")
		return string.sub(s, 1, spec.max)
	end
	return spec.default
end

local function cleanList(list, depth: number, budget)
	local out = {}
	if typeof(list) ~= "table" then return out end
	for _, raw in ipairs(list) do
		if budget.n >= Blocks.MaxBlocks then break end
		if typeof(raw) == "table" and typeof(raw.t) == "string" and Blocks.Types[raw.t] then
			local def = Blocks.Types[raw.t]
			if not def.container or depth < Blocks.MaxDepth then
				budget.n += 1
				local b = { t = raw.t, f = {} }
				local f = typeof(raw.f) == "table" and raw.f or {}
				for name, spec in pairs(def.fields) do
					b.f[name] = Blocks.CleanField(spec, f[name])
				end
				if def.container then
					b.body = cleanList(raw.body, depth + 1, budget)
					if def.elseBranch then b.alt = cleanList(raw.alt, depth + 1, budget) end
				end
				table.insert(out, b)
			end
		end
	end
	return out
end

-- rebuild a program from untrusted data
function Blocks.Clean(data)
	local budget = { n = 0 }
	if typeof(data) ~= "table" then return Blocks.New() end
	return { setup = cleanList(data.setup, 1, budget), loop = cleanList(data.loop, 1, budget) }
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
		local v = f[k]
		if v == nil and extra then v = extra[k] end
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

local function emit(list, depth: number, lines)
	local pad = string.rep("  ", depth)
	for _, b in ipairs(list) do
		local def = Blocks.Types[b.t]
		if def.container then
			table.insert(lines, pad .. fill(def.code, b.f, { var = "i" .. depth }))
			emit(b.body or {}, depth + 1, lines)
			if def.elseBranch and b.alt and #b.alt > 0 then
				table.insert(lines, pad .. "} else {")
				emit(b.alt, depth + 1, lines)
			end
			table.insert(lines, pad .. "}")
		else
			table.insert(lines, pad .. fill(def.code, b.f))
		end
	end
end

-- the CLite program for a block program, with the blocks embedded as a comment so the editor can reopen them
function Blocks.ToCLite(prog): string
	prog = Blocks.Clean(prog)
	local lines = {
		"// Made with blocks. Edit them in the Blocks tab, or change this code by hand (the blocks are then dropped).",
		Blocks.Marker .. HttpService:JSONEncode(prog),
		"void setup() {",
	}
	if uses(prog, "print") then table.insert(lines, "  Serial.begin(9600);") end
	emit(prog.setup, 1, lines)
	table.insert(lines, "}")
	table.insert(lines, "")
	table.insert(lines, "void loop() {")
	emit(prog.loop, 1, lines)
	table.insert(lines, "}")
	return table.concat(lines, "\n") .. "\n"
end

-- the block program stored in a CLite text, or nil. Only valid when the code is exactly what the blocks generate
-- (code edited by hand no longer matches its blocks).
function Blocks.FromCode(code: string?)
	if typeof(code) ~= "string" then return nil end
	local json = string.match(code, "\n?" .. string.gsub(Blocks.Marker, "([%/%@])", "%%%1") .. "([^\n]*)")
	if not json then return nil end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, json)
	if not ok then return nil end
	local prog = Blocks.Clean(data)
	-- compare the code without the marker line (JSON key order isn't guaranteed to round-trip)
	local function body(text: string): string
		return (string.gsub(text, "[^\n]*@blocks [^\n]*\n", ""))
	end
	if body(Blocks.ToCLite(prog)) ~= body(code) then return nil, "edited" end
	return prog
end

return Blocks
