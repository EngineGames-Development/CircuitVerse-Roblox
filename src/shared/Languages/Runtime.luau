-- CircuitVerse Runtime: the sandboxed tree-walking interpreter shared by CLite and PyLite.
--
-- Security model: user programs are parsed into an AST and evaluated here. They never become Luau
-- code (no loadstring), and they can only reach the outside world through the `natives` and
-- `modules` tables the host passes in (GPIO, Serial, displays, the virtual filesystem...).
--
-- Limits: instruction budget per tick (runaway loops just run slower, they cannot freeze the game),
-- call depth, list/heap size, string length and output buffer size. Exceeding a hard limit stops the
-- program with a runtime error that names the line.
--
-- Timing: each executed step costs STEP_TIME of virtual CPU time. delay()/time.sleep() suspend the
-- program until the virtual clock reaches the wake time; Tick() is driven by the circuit simulation
-- clock so programs and circuits share one timeline.

local Runtime = {}
Runtime.__index = Runtime

local STEP_TIME = 2e-6 -- seconds of virtual CPU time per interpreted step
local MAX_DEPTH = 64
local MAX_HEAP = 20000 -- total list/dict elements
local MAX_STR = 2048
local MAX_LIST = 4096

local BUDGET = {} -- unique yield markers
local SLEEP = {}
local BREAK = {}

export type Value = any

local function rtError(line: number?, msg: string): never
	error({ line = line or 0, msg = msg, runtime = true }, 0)
end
Runtime.Error = rtError

----------------------------------------------------------------- value helpers
local function newList(rt, items: { any }?)
	local l = { __k = "list", n = 0 }
	if items then
		for i, v in ipairs(items) do
			l[i] = v
		end
		l.n = #items
		rt:Alloc(l.n)
	end
	return l
end
Runtime.NewList = newList

local function isList(v)
	return typeof(v) == "table" and v.__k == "list"
end
local function isDict(v)
	return typeof(v) == "table" and v.__k == "dict"
end

local function typeName(v): string
	local t = typeof(v)
	if t == "table" then return v.__k or "object" end
	if t == "nil" then return "None" end
	return t
end

local function fmtNumber(v: number, float: boolean?, lang: string?): string
	if v ~= v then return "nan" end
	if v == math.huge then return "inf" end
	if v == -math.huge then return "-inf" end
	if float then
		if lang == "pylite" then
			if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%.1f", v) end
			return (string.format("%.10g", v))
		end
		return string.format("%.2f", v) -- Arduino prints floats with 2 decimals
	end
	if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
	return (string.format("%.10g", v))
end

function Runtime:ToStr(v, float: boolean?): string
	local t = typeof(v)
	if t == "string" then return v end
	if t == "number" then return fmtNumber(v, float, self.lang) end
	if t == "boolean" then
		if self.lang == "pylite" then return v and "True" or "False" end
		return v and "1" or "0"
	end
	if t == "nil" then return self.lang == "pylite" and "None" or "" end
	if isList(v) then
		local parts = {}
		for i = 1, math.min(v.n, 64) do
			local item = v[i]
			parts[i] = typeof(item) == "string" and ("'" .. item .. "'") or self:ToStr(item)
		end
		if v.n > 64 then table.insert(parts, "...") end
		return "[" .. table.concat(parts, ", ") .. "]"
	end
	if isDict(v) then
		local parts = {}
		for i, k in ipairs(v.keys) do
			if i > 32 then
				table.insert(parts, "...")
				break
			end
			local val = v.map[k]
			table.insert(
				parts,
				(typeof(k) == "string" and ("'" .. k .. "'") or self:ToStr(k)) .. ": " .. (typeof(val) == "string" and ("'" .. val .. "'") or self:ToStr(val))
			)
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	if typeof(v) == "table" and v.__k == "struct" then
		local parts = {}
		for _, f in ipairs(v.order) do
			table.insert(parts, f .. "=" .. self:ToStr(v.f[f]))
		end
		return v.name .. "{" .. table.concat(parts, ", ") .. "}"
	end
	if typeof(v) == "table" and v.__k == "range" then return "range(" .. v.start .. ", " .. v.stop .. ")" end
	if typeof(v) == "table" and (v.__k == "func" or v.__k == "native") then return "<function " .. tostring(v.name) .. ">" end
	return "<" .. typeName(v) .. ">"
end

local function toNum(v, line: number?): number
	local t = typeof(v)
	if t == "number" then return v end
	if t == "boolean" then return v and 1 or 0 end
	rtError(line, "Expected a number but got " .. typeName(v))
end
Runtime.ToNum = toNum

local function truthy(v): boolean
	local t = typeof(v)
	if t == "boolean" then return v end
	if t == "number" then return v ~= 0 end
	if t == "nil" then return false end
	if t == "string" then return #v > 0 end
	if isList(v) then return v.n > 0 end
	if isDict(v) then return #v.keys > 0 end
	return true
end
Runtime.Truthy = truthy

local function wrap(v: number, bits: number, signed: boolean): number
	local m = 2 ^ bits
	v = v % m
	if signed and v >= m / 2 then
		v -= m
	end
	return v
end

local function truncInt(v: number): number
	if v ~= v or v == math.huge or v == -math.huge then return 0 end
	return v >= 0 and math.floor(v) or math.ceil(v)
end

local COERCE = {
	int = function(v)
		return wrap(truncInt(v), 32, true)
	end,
	uint = function(v)
		return wrap(truncInt(v), 32, false)
	end,
	byte = function(v)
		return wrap(truncInt(v), 8, false)
	end,
	int8 = function(v)
		return wrap(truncInt(v), 8, true)
	end,
	int16 = function(v)
		return wrap(truncInt(v), 16, true)
	end,
	uint16 = function(v)
		return wrap(truncInt(v), 16, false)
	end,
	float = function(v)
		return v
	end,
}

function Runtime:Coerce(vtype: string?, v, line: number?)
	if vtype == nil or vtype == "any" or vtype == "void" then return v end
	if vtype == "bool" then return truthy(v) end
	if vtype == "string" then
		if typeof(v) == "string" then return v end
		return self:ToStr(v)
	end
	local f = COERCE[vtype]
	if f then
		if typeof(v) == "string" then rtError(line, "Cannot store text in a " .. vtype .. " variable") end
		return f(toNum(v, line))
	end
	if string.sub(vtype, 1, 7) == "struct:" then
		if typeof(v) ~= "table" or v.__k ~= "struct" or "struct:" .. v.name ~= vtype then rtError(line, "Expected a " .. string.sub(vtype, 8) .. " struct") end
		return self:CopyStruct(v)
	end
	return v
end

function Runtime:NewStruct(name: string, line: number?)
	local fields = self.prog.structs[name]
	if not fields then rtError(line, "Unknown struct " .. name) end
	local s = { __k = "struct", name = name, f = {}, types = {}, order = {} }
	for _, fd in ipairs(fields) do
		table.insert(s.order, fd.name)
		s.types[fd.name] = fd.type
		if fd.size then
			local n = toNum(self:Eval(fd.size), line)
			local l = newList(self)
			for i = 1, n do
				l[i] = self:DefaultValue(fd.type, line)
			end
			l.n = n
			l.etype = fd.type
			self:Alloc(n)
			s.f[fd.name] = l
		else
			s.f[fd.name] = self:DefaultValue(fd.type, line)
		end
	end
	return s
end

function Runtime:CopyStruct(v)
	local c = { __k = "struct", name = v.name, f = {}, types = v.types, order = v.order }
	for k, val in pairs(v.f) do
		if typeof(val) == "table" and val.__k == "struct" then
			c.f[k] = self:CopyStruct(val)
		else
			c.f[k] = val
		end
	end
	return c
end

function Runtime:DefaultValue(vtype: string, line: number?)
	if vtype == "bool" then return false end
	if vtype == "string" then return "" end
	if string.sub(vtype, 1, 7) == "struct:" then return self:NewStruct(string.sub(vtype, 8), line) end
	if vtype == "any" then return nil end
	return 0
end

function Runtime:Alloc(n: number)
	self.heap += n
	if self.heap > MAX_HEAP then rtError(self.line, "Out of memory: programs may use at most " .. MAX_HEAP .. " list/array elements") end
end

----------------------------------------------------------------- construction
-- opts: { lang, natives = { name -> fn(rt, args, nodes) }, modules = { name -> { fn... } },
--         stepsPerTick, output = fn(text) }
function Runtime.new(prog, opts)
	local self = setmetatable({}, Runtime)
	self.prog = prog
	self.lang = prog.lang
	self.natives = opts.natives or {}
	self.modules = opts.modules or {}
	self.stepsPerTick = opts.stepsPerTick or 600
	self.globals = {}
	self.frames = {}
	self.depth = 0
	self.heap = 0
	self.clock = 0
	self.status = "ready" -- ready | running | sleeping | paused | finished | error | stopped
	self.breakpoints = {}
	self.stepMode = false
	self.line = 0
	self.steps = 0
	self.totalSteps = 0
	self.onError = opts.onError
	-- built-in constants available to every program
	for k, v in pairs(opts.constants or {}) do
		self.globals[k] = { v = v, const = true }
	end
	return self
end

----------------------------------------------------------------- scopes
function Runtime:Frame()
	return self.frames[#self.frames]
end

function Runtime:Lookup(name: string, _line: number?)
	local fr = self:Frame()
	if fr then
		for i = #fr.scopes, 1, -1 do
			local cell = fr.scopes[i][name]
			if cell then return cell end
		end
	end
	local g = self.globals[name]
	if g then return g end
	return nil
end

function Runtime:Declare(name: string, value, vtype: string?, const: boolean?, _line: number?)
	local fr = self:Frame()
	local scope = fr and fr.scopes[#fr.scopes] or self.globals
	scope[name] = { v = value, t = vtype, const = const }
end

function Runtime:SetName(name: string, value, line: number?)
	if self.lang == "pylite" then
		local fr = self:Frame()
		if fr and not fr.globalNames[name] then
			local cell = fr.scopes[1][name]
			if cell then
				cell.v = value
			else
				fr.scopes[1][name] = { v = value }
			end
			return
		end
		local g = self.globals[name]
		if g and g.const then rtError(line, "Cannot assign to built-in name '" .. name .. "'") end
		if g then
			g.v = value
		else
			self.globals[name] = { v = value }
		end
		return
	end
	local cell = self:Lookup(name, line)
	if not cell then rtError(line, "'" .. name .. "' was not declared in this scope") end
	if cell.const then rtError(line, "Cannot assign to constant '" .. name .. "'") end
	cell.v = self:Coerce(cell.t, value, line)
end

----------------------------------------------------------------- stepping
function Runtime:Step(line: number)
	self.steps += 1
	self.totalSteps += 1
	self.clock += STEP_TIME
	self.line = line
	if self.steps >= self.budget then
		self.steps = 0
		coroutine.yield(BUDGET)
	end
end

function Runtime:Sleep(seconds: number)
	if seconds ~= seconds or seconds < 0 then seconds = 0 end
	coroutine.yield(SLEEP, seconds)
end

----------------------------------------------------------------- statements
function Runtime:ExecBlock(stmts, newScope: boolean)
	local fr = self:Frame()
	if newScope and fr then table.insert(fr.scopes, {}) end
	local signal, value = nil, nil
	for _, s in ipairs(stmts) do
		signal, value = self:Exec(s)
		if signal then break end
	end
	if newScope and fr then table.remove(fr.scopes) end
	return signal, value
end

function Runtime:Exec(s)
	local line = s.line
	self:Step(line)
	if self.debugging and (self.stepMode or self.breakpoints[line]) and self.lastBreak ~= s then
		self.lastBreak = s
		coroutine.yield(BREAK, line)
	end
	self.lastBreak = nil
	local k = s.k
	if k == "Expr" then
		self:Eval(s.e)
		return nil
	elseif k == "Block" then
		return self:ExecBlock(s.body, self.lang ~= "pylite")
	elseif k == "Var" then
		for _, d in ipairs(s.names) do
			local value
			if d.isArray then
				local size = d.size and toNum(self:Eval(d.size), line) or (d.list and #d.list or 0)
				size = truncInt(size)
				if size < 0 or size > MAX_LIST then rtError(line, "Array size " .. size .. " is out of range (max " .. MAX_LIST .. ")") end
				value = newList(self)
				value.etype = s.vtype
				value.fixed = true
				for i = 1, size do
					value[i] = self:DefaultValue(s.vtype, line)
				end
				value.n = size
				self:Alloc(size)
				if d.list then
					if #d.list > size then rtError(line, "Too many initialisers for array '" .. d.name .. "'") end
					for i, e in ipairs(d.list) do
						value[i] = self:Coerce(s.vtype, self:Eval(e), line)
					end
				end
			elseif d.list then
				if string.sub(s.vtype, 1, 7) ~= "struct:" then rtError(line, "Brace initialiser needs an array or struct") end
				value = self:NewStruct(string.sub(s.vtype, 8), line)
				for i, e in ipairs(d.list) do
					local fname = value.order[i]
					if not fname then rtError(line, "Too many initialisers for struct") end
					value.f[fname] = self:Coerce(value.types[fname], self:Eval(e), line)
				end
			elseif d.init then
				value = self:Coerce(s.vtype, self:Eval(d.init), line)
			else
				value = self:DefaultValue(s.vtype, line)
			end
			self:Declare(d.name, value, (not d.isArray) and s.vtype or nil, s.const, line)
		end
		return nil
	elseif k == "If" then
		if truthy(self:Eval(s.cond)) then
			return self:Exec(s.thenS)
		elseif s.elseS then
			return self:Exec(s.elseS)
		end
		return nil
	elseif k == "While" then
		while truthy(self:Eval(s.cond)) do
			local sig, val = self:Exec(s.body)
			if sig == "break" then break end
			if sig == "return" then return sig, val end
			self:Step(line)
		end
		return nil
	elseif k == "DoWhile" then
		repeat
			local sig, val = self:Exec(s.body)
			if sig == "break" then break end
			if sig == "return" then return sig, val end
		until not truthy(self:Eval(s.cond))
		return nil
	elseif k == "For" then
		local fr = self:Frame()
		if fr then table.insert(fr.scopes, {}) end
		if s.init then self:Exec(s.init) end
		local sig, val = nil, nil
		while s.cond == nil or truthy(self:Eval(s.cond)) do
			sig, val = self:Exec(s.body)
			if sig == "break" then
				sig = nil
				break
			end
			if sig == "return" then break end
			sig = nil
			if s.step then self:Eval(s.step) end
			self:Step(line)
		end
		if fr then table.remove(fr.scopes) end
		return sig, val
	elseif k == "ForIn" then
		local iter = self:Eval(s.iter)
		local function body(item, item2)
			self:SetName(s.var, item, line)
			if s.var2 then self:SetName(s.var2, item2, line) end
			return self:Exec(s.body)
		end
		local function handle(sig, val)
			if sig == "break" then return true, nil, nil end
			if sig == "return" then return true, sig, val end
			return false, nil, nil
		end
		if typeof(iter) == "table" and iter.__k == "range" then
			local i = iter.start
			while (iter.step > 0 and i < iter.stop) or (iter.step < 0 and i > iter.stop) do
				local stop, sig, val = handle(body(i))
				if stop then return sig, val end
				i += iter.step
			end
		elseif isList(iter) then
			local i = 1
			while i <= iter.n do
				local item = iter[i]
				if s.var2 and isList(item) then
					local stop, sig, val = handle(body(item[1], item[2]))
					if stop then return sig, val end
				else
					local stop, sig, val = handle(body(item))
					if stop then return sig, val end
				end
				i += 1
			end
		elseif isDict(iter) then
			for _, key in ipairs(table.clone(iter.keys)) do
				local stop, sig, val = handle(body(key, iter.map[key]))
				if stop then return sig, val end
			end
		elseif typeof(iter) == "string" then
			for i = 1, #iter do
				local stop, sig, val = handle(body(string.sub(iter, i, i)))
				if stop then return sig, val end
			end
		else
			rtError(line, "Cannot iterate over " .. typeName(iter))
		end
		return nil
	elseif k == "Switch" then
		local v = self:Eval(s.e)
		local start = nil
		for i, c in ipairs(s.cases) do
			if not c.default then
				for _, ce in ipairs(c.values) do
					if self:Eval(ce) == v then
						start = i
						break
					end
				end
			end
			if start then break end
		end
		if not start then
			for i, c in ipairs(s.cases) do
				if c.default then
					start = i
					break
				end
			end
		end
		if start then
			-- C fall-through semantics
			for i = start, #s.cases do
				local sig, val = self:ExecBlock(s.cases[i].body, false)
				if sig == "break" then return nil end
				if sig then return sig, val end
			end
		end
		return nil
	elseif k == "Break" then
		return "break"
	elseif k == "Continue" then
		return "continue"
	elseif k == "Return" then
		return "return", s.e and self:Eval(s.e) or nil
	elseif k == "Global" then
		local fr = self:Frame()
		if fr then
			for _, n in ipairs(s.names) do
				fr.globalNames[n] = true
			end
		end
		return nil
	elseif k == "Try" then
		local ok, sig, val = pcall(self.ExecBlock, self, s.body.body, false)
		local outSig, outVal = nil, nil
		if ok then
			outSig, outVal = sig, val
		else
			local err = sig
			if typeof(err) ~= "table" or not err.runtime then error(err, 0) end
			if err.fatal then error(err, 0) end
			if s.handler then
				if s.errName then self:SetName(s.errName, err.msg, line) end
				outSig, outVal = self:ExecBlock(s.handler.body, false)
			else
				if s.finally then self:ExecBlock(s.finally.body, false) end
				error(err, 0)
			end
		end
		if s.finally then
			local fs, fv = self:ExecBlock(s.finally.body, false)
			if fs then return fs, fv end
		end
		return outSig, outVal
	elseif k == "Unpack" then
		local v = self:Eval(s.value)
		if not isList(v) then rtError(line, "Cannot unpack " .. typeName(v)) end
		if v.n ~= #s.targets then rtError(line, "Expected " .. #s.targets .. " values to unpack, got " .. v.n) end
		for i, t in ipairs(s.targets) do
			self:AssignTo(t, v[i], line)
		end
		return nil
	end
	rtError(line, "Unsupported statement " .. tostring(k))
end

----------------------------------------------------------------- expressions
local function arith(rt, op: string, a, b, node)
	local line = node.line
	local py = node.py
	if op == "+" then
		if typeof(a) == "string" or typeof(b) == "string" then
			if py and (typeof(a) ~= "string" or typeof(b) ~= "string") then
				rtError(line, "Cannot add " .. typeName(a) .. " and " .. typeName(b) .. " (use str())")
			end
			local s = rt:ToStr(a, node.a.float) .. rt:ToStr(b, node.b.float)
			if #s > MAX_STR then rtError(line, "String too long (max " .. MAX_STR .. ")") end
			return s
		end
		if isList(a) and isList(b) then
			local l = newList(rt)
			for i = 1, a.n do
				l[i] = a[i]
			end
			for i = 1, b.n do
				l[a.n + i] = b[i]
			end
			l.n = a.n + b.n
			rt:Alloc(l.n)
			return l
		end
		return toNum(a, line) + toNum(b, line)
	elseif op == "-" then
		return toNum(a, line) - toNum(b, line)
	elseif op == "*" then
		if py and typeof(a) == "string" and typeof(b) == "number" then
			if #a * b > MAX_STR then rtError(line, "String too long") end
			return string.rep(a, math.max(0, b))
		end
		if py and isList(a) and typeof(b) == "number" then
			local l = newList(rt)
			for r = 0, b - 1 do
				for i = 1, a.n do
					l[r * a.n + i] = a[i]
				end
			end
			l.n = math.max(0, a.n * b)
			rt:Alloc(l.n)
			return l
		end
		return toNum(a, line) * toNum(b, line)
	elseif op == "/" then
		local x, y = toNum(a, line), toNum(b, line)
		if py or node.float then
			if y == 0 then
				if py then rtError(line, "ZeroDivisionError: division by zero") end
				return x / y
			end
			return x / y
		end
		if y == 0 then rtError(line, "Integer division by zero") end
		return truncInt(x / y)
	elseif op == "//" then
		local x, y = toNum(a, line), toNum(b, line)
		if y == 0 then rtError(line, "ZeroDivisionError: integer division by zero") end
		return math.floor(x / y)
	elseif op == "%" then
		local x, y = toNum(a, line), toNum(b, line)
		if y == 0 then rtError(line, "Modulo by zero") end
		if py then return x - math.floor(x / y) * y end
		return math.fmod(x, y)
	elseif op == "**" then
		return toNum(a, line) ^ toNum(b, line)
	elseif op == "&" then
		return wrap(bit32.band(toNum(a, line) % 2 ^ 32, toNum(b, line) % 2 ^ 32), 32, true)
	elseif op == "|" then
		return wrap(bit32.bor(toNum(a, line) % 2 ^ 32, toNum(b, line) % 2 ^ 32), 32, true)
	elseif op == "^" then
		return wrap(bit32.bxor(toNum(a, line) % 2 ^ 32, toNum(b, line) % 2 ^ 32), 32, true)
	elseif op == "<<" then
		local n = toNum(b, line)
		if n < 0 or n > 31 then return 0 end
		return wrap(bit32.lshift(toNum(a, line) % 2 ^ 32, n), 32, true)
	elseif op == ">>" then
		local n = toNum(b, line)
		if n < 0 or n > 31 then return 0 end
		return wrap(bit32.arshift(toNum(a, line) % 2 ^ 32, n), 32, true)
	end
	-- comparisons
	if op == "==" or op == "!=" then
		local eq
		if (typeof(a) == "number" or typeof(a) == "boolean") and (typeof(b) == "number" or typeof(b) == "boolean") then
			eq = toNum(a) == toNum(b)
		else
			eq = a == b
		end
		if op == "==" then return eq end
		return not eq
	end
	if op == "in" or op == "notin" then
		local found = false
		if isList(b) then
			for i = 1, b.n do
				if b[i] == a then
					found = true
					break
				end
			end
		elseif isDict(b) then
			found = b.map[a] ~= nil
		elseif typeof(b) == "string" and typeof(a) == "string" then
			found = string.find(b, a, 1, true) ~= nil
		else
			rtError(line, "'in' needs a list, dict or string on the right")
		end
		if op == "in" then return found end
		return not found
	end
	local x, y
	if typeof(a) == "string" and typeof(b) == "string" then
		x, y = a, b
	else
		x, y = toNum(a, line), toNum(b, line)
	end
	if op == "<" then return x < y end
	if op == ">" then return x > y end
	if op == "<=" then return x <= y end
	if op == ">=" then return x >= y end
	rtError(line, "Unknown operator " .. op)
end

function Runtime:IndexGet(obj, idx, line: number?)
	if isList(obj) then
		local i = toNum(idx, line)
		if i ~= math.floor(i) then rtError(line, "Index must be a whole number") end
		if self.lang == "pylite" and i < 0 then
			i += obj.n
		end
		if i < 0 or i >= obj.n then rtError(line, "Index " .. i .. " is out of bounds (size " .. obj.n .. ")") end
		return obj[i + 1]
	elseif isDict(obj) then
		local v = obj.map[idx]
		if v == nil then rtError(line, "KeyError: " .. self:ToStr(idx)) end
		return v
	elseif typeof(obj) == "string" then
		local i = toNum(idx, line)
		if i < 0 then
			i += #obj
		end
		if i < 0 or i >= #obj then rtError(line, "String index out of range") end
		if self.lang == "clite" then return string.byte(obj, i + 1) end
		return string.sub(obj, i + 1, i + 1)
	end
	rtError(line, "Cannot index " .. typeName(obj))
end

function Runtime:IndexSet(obj, idx, value, line: number?)
	if isList(obj) then
		local i = toNum(idx, line)
		if i ~= math.floor(i) then rtError(line, "Index must be a whole number") end
		if self.lang == "pylite" and i < 0 then
			i += obj.n
		end
		if i < 0 or i >= obj.n then rtError(line, "Index " .. i .. " is out of bounds (size " .. obj.n .. ")") end
		obj[i + 1] = obj.etype and self:Coerce(obj.etype, value, line) or value
		return
	elseif isDict(obj) then
		if typeof(idx) ~= "string" and typeof(idx) ~= "number" and typeof(idx) ~= "boolean" then
			rtError(line, "Dict keys must be numbers, strings or booleans")
		end
		if obj.map[idx] == nil then
			table.insert(obj.keys, idx)
			self:Alloc(1)
		end
		obj.map[idx] = value
		return
	end
	rtError(line, "Cannot assign into " .. typeName(obj))
end

function Runtime:AssignTo(target, value, line: number?)
	local k = target.k
	if k == "Name" then
		self:SetName(target.name, value, line)
	elseif k == "Index" then
		self:IndexSet(self:Eval(target.obj), self:Eval(target.idx), value, line)
	elseif k == "Member" then
		local obj = self:Eval(target.obj)
		if typeof(obj) ~= "table" or obj.__k ~= "struct" then rtError(line, "Cannot set field '" .. target.name .. "' on " .. typeName(obj)) end
		if obj.f[target.name] == nil and obj.types[target.name] == nil then rtError(line, obj.name .. " has no field '" .. target.name .. "'") end
		obj.f[target.name] = self:Coerce(obj.types[target.name], value, line)
	else
		rtError(line, "Cannot assign to this expression")
	end
end

function Runtime:Eval(e)
	local k = e.k
	if k == "Num" then return e.v end
	if k == "Str" then return e.v end
	if k == "Bool" then return e.v end
	if k == "Nil" then return nil end
	if k == "Name" then
		local cell = self:Lookup(e.name, e.line)
		if cell then return cell.v end
		local fn = self.prog.funcs[e.name]
		if fn then return { __k = "func", name = e.name, def = fn } end
		local nat = self.natives[e.name]
		if nat then return { __k = "native", name = e.name, fn = nat } end
		local mod = self.moduleAlias and self.moduleAlias[e.name]
		if mod then return { __k = "module", name = mod } end
		rtError(e.line, (self.lang == "pylite" and "NameError: " or "") .. "'" .. e.name .. "' is not defined")
	end
	self:Step(e.line)
	if k == "Binary" then
		return arith(self, e.op, self:Eval(e.a), self:Eval(e.b), e)
	elseif k == "Logical" then
		local a = self:Eval(e.a)
		if e.op == "and" then
			if not truthy(a) then return e.py and a or false end
			local b = self:Eval(e.b)
			return e.py and b or truthy(b)
		else
			if truthy(a) then return e.py and a or true end
			local b = self:Eval(e.b)
			return e.py and b or truthy(b)
		end
	elseif k == "Unary" then
		local v = self:Eval(e.e)
		if e.op == "not" then return not truthy(v) end
		if e.op == "-" then return -toNum(v, e.line) end
		if e.op == "+" then return toNum(v, e.line) end
		if e.op == "~" then return wrap(bit32.bnot(toNum(v, e.line) % 2 ^ 32), 32, true) end
	elseif k == "Ternary" then
		if truthy(self:Eval(e.c)) then return self:Eval(e.a) end
		return self:Eval(e.b)
	elseif k == "Assign" then
		local value = self:Eval(e.value)
		if e.op ~= "=" then
			local cur = self:Eval(e.target)
			local op = string.sub(e.op, 1, #e.op - 1)
			value = arith(self, op, cur, value, { line = e.line, py = self.lang == "pylite", float = e.float, a = e.target, b = e.value })
		end
		self:AssignTo(e.target, value, e.line)
		return self:Eval(e.target)
	elseif k == "IncDec" then
		local cur = toNum(self:Eval(e.target), e.line)
		local new = e.op == "++" and cur + 1 or cur - 1
		self:AssignTo(e.target, new, e.line)
		if e.prefix then return self:Eval(e.target) end
		return cur
	elseif k == "Index" then
		return self:IndexGet(self:Eval(e.obj), self:Eval(e.idx), e.line)
	elseif k == "Slice" then
		local obj = self:Eval(e.obj)
		local n = isList(obj) and obj.n or (typeof(obj) == "string" and #obj or nil)
		if not n then rtError(e.line, "Cannot slice " .. typeName(obj)) end
		local lo = e.lo and toNum(self:Eval(e.lo), e.line) or 0
		local hi = e.hi and toNum(self:Eval(e.hi), e.line) or n
		if lo < 0 then
			lo += n
		end
		if hi < 0 then
			hi += n
		end
		lo, hi = math.clamp(lo, 0, n), math.clamp(hi, 0, n)
		if typeof(obj) == "string" then return string.sub(obj, lo + 1, hi) end
		local l = newList(self)
		for i = lo + 1, hi do
			l.n += 1
			l[l.n] = obj[i]
		end
		self:Alloc(l.n)
		return l
	elseif k == "Member" then
		local obj = self:Eval(e.obj)
		if typeof(obj) == "table" and obj.__k == "struct" then
			local v = obj.f[e.name]
			if v == nil and obj.types[e.name] == nil then rtError(e.line, obj.name .. " has no field '" .. e.name .. "'") end
			return v
		end
		if typeof(obj) == "table" and obj.__k == "module" then
			local mod = self.modules[obj.name]
			local v = mod and mod[e.name]
			if v == nil then rtError(e.line, "Module '" .. obj.name .. "' has no member '" .. e.name .. "'") end
			if typeof(v) == "function" then return { __k = "native", name = obj.name .. "." .. e.name, fn = v } end
			return v
		end
		rtError(e.line, "Cannot read '" .. e.name .. "' of " .. typeName(obj))
	elseif k == "Call" then
		return self:EvalCall(e)
	elseif k == "List" then
		local items = {}
		for i, it in ipairs(e.items) do
			items[i] = self:Eval(it)
		end
		return newList(self, items)
	elseif k == "Tuple" then
		local items = {}
		for i, it in ipairs(e.items) do
			items[i] = self:Eval(it)
		end
		return newList(self, items)
	elseif k == "Dict" then
		local d = { __k = "dict", keys = {}, map = {} }
		for i, ke in ipairs(e.keys) do
			self:IndexSet(d, self:Eval(ke), self:Eval(e.vals[i]), e.line)
		end
		return d
	elseif k == "Cast" then
		local v = self:Eval(e.e)
		return self:Coerce(e.ctype, v, e.line)
	elseif k == "FString" then
		local buf = {}
		for _, p in ipairs(e.parts) do
			if p.k == "Str" then
				table.insert(buf, p.v)
			else
				local v = self:Eval(p.e)
				local spec = p.spec
				if spec and spec ~= "" then
					local digits = string.match(spec, "^%.(%d+)f$")
					if digits and typeof(v) == "number" then
						table.insert(buf, string.format("%." .. digits .. "f", v))
					elseif string.match(spec, "^%d+$") then
						local s = self:ToStr(v)
						table.insert(buf, string.rep(" ", math.max(0, tonumber(spec) :: number - #s)) .. s)
					else
						table.insert(buf, self:ToStr(v))
					end
				else
					table.insert(buf, self:ToStr(v))
				end
			end
		end
		local s = table.concat(buf)
		if #s > MAX_STR then rtError(e.line, "String too long") end
		return s
	elseif k == "Seq" then
		self:Eval(e.a)
		return self:Eval(e.b)
	end
	rtError(e.line, "Unsupported expression " .. tostring(k))
end

-- Methods on built-in value types (list.append, str.upper, String.length() ...)
local METHODS = {}
METHODS.list = {
	append = function(rt, l, args, line)
		if l.fixed then rtError(line, "Fixed-size arrays cannot grow") end
		if l.n >= MAX_LIST then rtError(line, "List too long (max " .. MAX_LIST .. ")") end
		rt:Alloc(1)
		l.n += 1
		l[l.n] = args[1]
		return nil
	end,
	pop = function(_rt, l, args, line)
		if l.n == 0 then rtError(line, "pop from empty list") end
		local idx = args[1] and (toNum(args[1], line) + 1) or l.n
		if idx < 1 or idx > l.n then rtError(line, "pop index out of range") end
		local v = l[idx]
		for i = idx, l.n - 1 do
			l[i] = l[i + 1]
		end
		l[l.n] = nil
		l.n -= 1
		return v
	end,
	insert = function(rt, l, args, line)
		local idx = math.clamp(toNum(args[1], line), 0, l.n) + 1
		rt:Alloc(1)
		for i = l.n, idx, -1 do
			l[i + 1] = l[i]
		end
		l[idx] = args[2]
		l.n += 1
		return nil
	end,
	clear = function(_rt, l)
		for i = 1, l.n do
			l[i] = nil
		end
		l.n = 0
		return nil
	end,
	index = function(_rt, l, args, line)
		for i = 1, l.n do
			if l[i] == args[1] then return i - 1 end
		end
		rtError(line, "ValueError: value is not in list")
	end,
	count = function(_rt, l, args)
		local c = 0
		for i = 1, l.n do
			if l[i] == args[1] then
				c += 1
			end
		end
		return c
	end,
	remove = function(_rt, l, args, line)
		for i = 1, l.n do
			if l[i] == args[1] then
				for j = i, l.n - 1 do
					l[j] = l[j + 1]
				end
				l[l.n] = nil
				l.n -= 1
				return nil
			end
		end
		rtError(line, "ValueError: value is not in list")
	end,
}
METHODS.dict = {
	get = function(_rt, d, args)
		local v = d.map[args[1]]
		if v == nil then return args[2] end
		return v
	end,
	keys = function(rt, d)
		return newList(rt, table.clone(d.keys))
	end,
	values = function(rt, d)
		local out = {}
		for i, k in ipairs(d.keys) do
			out[i] = d.map[k]
		end
		return newList(rt, out)
	end,
	items = function(rt, d)
		local out = {}
		for i, k in ipairs(d.keys) do
			out[i] = newList(rt, { k, d.map[k] })
		end
		return newList(rt, out)
	end,
}
METHODS.string = {
	upper = function(_rt, s)
		return string.upper(s)
	end,
	lower = function(_rt, s)
		return string.lower(s)
	end,
	toUpperCase = function(_rt, s)
		return string.upper(s)
	end,
	toLowerCase = function(_rt, s)
		return string.lower(s)
	end,
	strip = function(_rt, s)
		return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
	end,
	trim = function(_rt, s)
		return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
	end,
	length = function(_rt, s)
		return #s
	end,
	toInt = function(_rt, s)
		return truncInt(tonumber(string.match(s, "^%s*([%-%+]?%d+)")) or 0)
	end,
	toFloat = function(_rt, s)
		return tonumber(string.match(s, "^%s*([%-%+]?[%d%.]+)")) or 0
	end,
	indexOf = function(rt, s, args)
		local i = string.find(s, rt:ToStr(args[1]), 1, true)
		return i and i - 1 or -1
	end,
	find = function(rt, s, args)
		local i = string.find(s, rt:ToStr(args[1]), 1, true)
		return i and i - 1 or -1
	end,
	startswith = function(rt, s, args)
		local p = rt:ToStr(args[1])
		return string.sub(s, 1, #p) == p
	end,
	startsWith = function(rt, s, args)
		local p = rt:ToStr(args[1])
		return string.sub(s, 1, #p) == p
	end,
	endswith = function(rt, s, args)
		local p = rt:ToStr(args[1])
		return p == "" or string.sub(s, -#p) == p
	end,
	substring = function(_rt, s, args, line)
		local a = toNum(args[1], line)
		local b = args[2] and toNum(args[2], line) or #s
		return string.sub(s, a + 1, b)
	end,
	charAt = function(_rt, s, args, line)
		local i = toNum(args[1], line)
		return string.byte(s, i + 1) or 0
	end,
	replace = function(rt, s, args)
		local from, to = rt:ToStr(args[1]), rt:ToStr(args[2])
		if from == "" then return s end
		local out = {}
		local i = 1
		while true do
			local a, b = string.find(s, from, i, true)
			if not a then
				table.insert(out, string.sub(s, i))
				break
			end
			table.insert(out, string.sub(s, i, a - 1))
			table.insert(out, to)
			i = b + 1
			if #out > 2000 then break end
		end
		local r = table.concat(out)
		if #r > MAX_STR then rtError(nil, "String too long") end
		return r
	end,
	split = function(rt, s, args)
		local sep = args[1] and rt:ToStr(args[1]) or nil
		local parts = {}
		if sep == nil or sep == "" then
			for w in string.gmatch(s, "%S+") do
				table.insert(parts, w)
			end
		else
			local i = 1
			while true do
				local a, b = string.find(s, sep, i, true)
				if not a then
					table.insert(parts, string.sub(s, i))
					break
				end
				table.insert(parts, string.sub(s, i, a - 1))
				i = b + 1
				if #parts > 512 then break end
			end
		end
		return newList(rt, parts)
	end,
	join = function(rt, s, args, line)
		local l = args[1]
		if not isList(l) then rtError(line, "join() needs a list") end
		local parts = {}
		for i = 1, l.n do
			parts[i] = rt:ToStr(l[i])
		end
		return table.concat(parts, s)
	end,
	isdigit = function(_rt, s)
		return #s > 0 and string.match(s, "^%d+$") ~= nil
	end,
}

function Runtime:CallValue(fnv, args, nodes, line: number)
	if typeof(fnv) ~= "table" then rtError(line, "'" .. self:ToStr(fnv) .. "' is not a function") end
	if fnv.__k == "native" then
		return fnv.fn(self, args, nodes, line)
	elseif fnv.__k == "func" then
		return self:CallUser(fnv.def, args, line)
	end
	rtError(line, typeName(fnv) .. " is not callable")
end

function Runtime:CallUser(def, args, line: number)
	if #args ~= #def.params then rtError(line, def.name .. "() takes " .. #def.params .. " argument(s) but " .. #args .. " were given") end
	if self.depth >= MAX_DEPTH then rtError(line, "Stack overflow: call depth exceeded " .. MAX_DEPTH .. " (runaway recursion?)") end
	local scope = {}
	for i, p in ipairs(def.params) do
		local v = args[i]
		if p.isArray then
			if not isList(v) then rtError(line, "Argument '" .. p.name .. "' must be an array") end
		elseif self.lang ~= "pylite" then
			v = self:Coerce(p.type, v, line)
		end
		scope[p.name] = { v = v, t = (not p.isArray and self.lang ~= "pylite") and p.type or nil }
	end
	self.depth += 1
	table.insert(self.frames, { scopes = { scope }, globalNames = {}, name = def.name })
	local sig, val = self:ExecBlock(def.body.body, false)
	table.remove(self.frames)
	self.depth -= 1
	if sig == "return" then
		if self.lang ~= "pylite" then
			if def.rtype == "void" then return nil end
			return self:Coerce(def.rtype, val, line)
		end
		return val
	end
	if self.lang ~= "pylite" and def.rtype ~= "void" and def.rtype ~= "any" then return self:DefaultValue(def.rtype, line) end
	return nil
end

function Runtime:EvalCall(e)
	local line = e.line
	local callee = e.callee
	local args = {}
	for i, a in ipairs(e.args) do
		args[i] = self:Eval(a)
	end
	if callee.k == "Name" then
		local name = callee.name
		local fn = self.prog.funcs[name]
		if fn then return self:CallUser(fn, args, line) end
		local cell = self:Lookup(name, line)
		if cell then return self:CallValue(cell.v, args, e.args, line) end
		local nat = self.natives[name]
		if nat then return nat(self, args, e.args, line) end
		if self.prog.structs[name] then return self:NewStruct(name, line) end
		rtError(line, (self.lang == "pylite" and "NameError: " or "") .. "'" .. name .. "' is not defined")
	elseif callee.k == "Member" then
		-- object-style natives: Serial.println, lcd.print, gpio.setup ...
		if callee.obj.k == "Name" and not self:Lookup(callee.obj.name) then
			local objName = callee.obj.name
			local modName = self.moduleAlias and self.moduleAlias[objName] or objName
			local mod = self.modules[modName]
			if mod then
				local f = mod[callee.name]
				if typeof(f) ~= "function" then rtError(line, "'" .. objName .. "' has no function '" .. callee.name .. "'") end
				return f(self, args, e.args, line)
			end
			local nat = self.natives[objName .. "." .. callee.name]
			if nat then return nat(self, args, e.args, line) end
			if self.natives[objName .. ".__any"] then return self.natives[objName .. ".__any"](self, callee.name, args, e.args, line) end
		end
		local obj = self:Eval(callee.obj)
		local tn = typeName(obj)
		local methods = METHODS[tn]
		local m = methods and methods[callee.name]
		if m then return m(self, obj, args, line) end
		if tn == "module" then
			local mod = self.modules[obj.name]
			local f = mod and mod[callee.name]
			if typeof(f) == "function" then return f(self, args, e.args, line) end
		end
		rtError(line, tn .. " has no method '" .. callee.name .. "'")
	end
	return self:CallValue(self:Eval(callee), args, e.args, line)
end

----------------------------------------------------------------- lifecycle
function Runtime:Main()
	if self.lang == "pylite" then
		self.moduleAlias = {}
		for _, imp in ipairs(self.prog.imports or {}) do
			local base = imp.mod
			if not self.modules[base] then
				rtError(imp.line, "ModuleNotFoundError: no module named '" .. base .. "' (available: " .. self:ModuleList() .. ")")
			end
			if imp.from then
				local mod = self.modules[base]
				if imp.from == "*" then
					for k, v in pairs(mod) do
						if typeof(v) == "function" then
							self.natives[k] = v
						else
							self.globals[k] = { v = v }
						end
					end
				else
					for _, n in ipairs(imp.from) do
						local v = mod[n]
						if v == nil then rtError(imp.line, "ImportError: cannot import '" .. n .. "' from '" .. base .. "'") end
						if typeof(v) == "function" then
							self.natives[n] = v
						else
							self.globals[n] = { v = v }
						end
					end
				end
			else
				self.moduleAlias[imp.alias] = base
			end
		end
		self:ExecBlock(self.prog.globals, false)
		return
	end
	-- CLite: globals, then setup() once, then loop() forever
	for _, g in ipairs(self.prog.globals) do
		self:Exec(g)
	end
	local setup, loop = self.prog.funcs.setup, self.prog.funcs.loop
	if not setup then rtError(0, "Missing 'void setup()' function") end
	if not loop then rtError(0, "Missing 'void loop()' function") end
	self:CallUser(setup, {}, setup.line)
	while true do
		self:CallUser(loop, {}, loop.line)
		self:Step(loop.line)
	end
end

function Runtime:ModuleList(): string
	local names = {}
	for k in pairs(self.modules) do
		table.insert(names, k)
	end
	table.sort(names)
	return table.concat(names, ", ")
end

function Runtime:Start()
	self.status = "running"
	self.co = coroutine.create(function()
		local ok, err = pcall(self.Main, self)
		if not ok then
			if typeof(err) ~= "table" then err = { line = self.line, msg = "Internal error: " .. tostring(err) } end
			return "error", err
		end
		return "done"
	end)
end

-- Run the program for the virtual time window [t0, t0 + dt).
function Runtime:Tick(t0: number, dt: number)
	if not self.co then return end
	local tEnd = t0 + dt
	if self.clock < t0 then self.clock = t0 end
	local guard = 0
	while self.status == "running" or self.status == "sleeping" do
		guard += 1
		if guard > 64 then break end
		if self.wake then
			if self.wake >= tEnd then
				self.status = "sleeping"
				break
			end
			self.clock = math.max(self.clock, self.wake)
			self.wake = nil
		end
		self.status = "running"
		self.budget = self.stepsPerTick
		self.steps = 0
		local ok, a, b = coroutine.resume(self.co)
		if not ok then
			self.status = "error"
			self.error = { line = self.line, msg = "Internal error: " .. tostring(a) }
			break
		end
		if coroutine.status(self.co) == "dead" then
			if a == "error" then
				self.status = "error"
				self.error = b
				if self.onError then self.onError(b) end
			else
				self.status = "finished"
			end
			break
		end
		if a == SLEEP then
			self.wake = self.clock + b
			self.status = "sleeping"
		elseif a == BREAK then
			self.status = "paused"
			self.pausedLine = b
			break
		elseif a == BUDGET then
			break -- CPU time for this window used up
		end
	end
end

function Runtime:Continue(step: boolean?)
	if self.status ~= "paused" then return end
	self.stepMode = step == true
	self.status = "running"
end

function Runtime:Stop()
	self.status = "stopped"
	self.co = nil
end

function Runtime:SetBreakpoints(lines: { [number]: boolean })
	self.breakpoints = lines
	self.debugging = next(lines) ~= nil or self.stepMode
end

function Runtime:EnableDebug(on: boolean)
	self.debugging = on
end

-- Variable snapshot for the debugger panel.
function Runtime:Snapshot()
	local out = {}
	local fr = self:Frame()
	if fr then
		for i = #fr.scopes, 1, -1 do
			for name, cell in pairs(fr.scopes[i]) do
				table.insert(out, { scope = fr.name, name = name, value = self:ToStr(cell.v, cell.t == "float") })
			end
		end
	end
	for name, cell in pairs(self.globals) do
		if not cell.const then table.insert(out, { scope = "global", name = name, value = self:ToStr(cell.v, cell.t == "float") }) end
	end
	table.sort(out, function(a, b)
		return a.scope == b.scope and a.name < b.name or a.scope > b.scope
	end)
	return out
end

Runtime.METHODS = METHODS
Runtime.FormatNumber = fmtNumber
return Runtime
