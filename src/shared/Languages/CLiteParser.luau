-- CircuitVerse CLite parser: a restricted, C/Arduino-flavoured language. Produces the shared AST
-- interpreted by Languages/Runtime. See docs PROGRAMMING_LANGUAGE.md for the grammar.
-- Supported: #define constants, global/local variables with types, const, 1-D arrays with
-- initialiser lists, simple structs, functions (with recursion), if/else, while, do-while, for,
-- switch/case, break/continue/return, all C arithmetic/bitwise/logical/assignment operators,
-- ternary, casts and C-style integer division. Not supported: pointers, references, classes,
-- templates, multi-dimensional arrays, goto, the preprocessor beyond #define.

local Lexer = require(script.Parent.Lexer)

local Parser = {}
Parser.__index = Parser

local BASE_TYPES = {
	int = "int",
	long = "int",
	short = "int",
	byte = "byte",
	char = "int",
	bool = "bool",
	boolean = "bool",
	float = "float",
	double = "float",
	void = "void",
	String = "string",
	size_t = "uint",
	uint8_t = "byte",
	uint16_t = "uint16",
	uint32_t = "uint",
	int8_t = "int8",
	int16_t = "int16",
	int32_t = "int",
	unsigned = "uint",
	word = "uint16",
}
local QUALIFIERS = { const = true, static = true, volatile = true, signed = true, unsigned = true, long = true, short = true }
local FLOAT_NATIVES = {
	sqrt = true,
	pow = true,
	sin = true,
	cos = true,
	tan = true,
	atan = true,
	atan2 = true,
	asin = true,
	acos = true,
	log = true,
	log10 = true,
	exp = true,
	fabs = true,
	floor = true,
	ceil = true,
	round = true,
	float = true,
	radians = true,
	degrees = true,
}
local FLOAT_MEMBERS = {
	["imu.ax"] = true,
	["imu.ay"] = true,
	["imu.az"] = true,
	["imu.gx"] = true,
	["imu.gy"] = true,
	["imu.gz"] = true,
	["env.temperature"] = true,
	["env.humidity"] = true,
	["env.pressure"] = true,
	["Serial.parseFloat"] = true,
}

local function fail(line: number, msg: string): never
	error({ line = line, msg = msg }, 0)
end

local function preprocess(toks)
	-- #define substitution (object-like macros only)
	local defs = {}
	local out = {}
	for _, t in ipairs(toks) do
		if t.t == "define" then
			local ok, sub = pcall(Lexer.Tokenize, t.v.value, "c")
			if not ok then fail(t.line, "Bad #define value for " .. t.v.name) end
			table.remove(sub) -- eof
			defs[t.v.name] = sub
		elseif t.t == "id" and defs[t.v] then
			for _, s in ipairs(defs[t.v]) do
				table.insert(out, { t = s.t, v = s.v, line = t.line, float = s.float })
			end
		else
			table.insert(out, t)
		end
	end
	return out
end

function Parser.new(src: string)
	local self = setmetatable({}, Parser)
	self.toks = preprocess(Lexer.Tokenize(src, "c"))
	self.pos = 1
	self.structs = {}
	self.funcFloat = {}
	self.scopes = { {} } -- name -> {float = bool, type = string}
	return self
end

function Parser:peek(o: number?)
	return self.toks[self.pos + (o or 0)]
end
function Parser:next()
	local t = self.toks[self.pos]
	self.pos += 1
	return t
end
function Parser:isOp(v: string, o: number?): boolean
	local t = self:peek(o)
	return t.t == "op" and t.v == v
end
function Parser:isId(v: string, o: number?): boolean
	local t = self:peek(o)
	return t.t == "id" and t.v == v
end
function Parser:accept(v: string): boolean
	if self:isOp(v) or self:isId(v) then
		self.pos += 1
		return true
	end
	return false
end
function Parser:expect(v: string)
	local t = self:peek()
	if (t.t == "op" or t.t == "id") and t.v == v then
		self.pos += 1
		return t
	end
	fail(t.line, "Expected '" .. v .. "' but found " .. (t.v ~= nil and ("'" .. tostring(t.v) .. "'") or t.t))
end
function Parser:ident(): string
	local t = self:next()
	if t.t ~= "id" then fail(t.line, "Expected a name") end
	return t.v
end

function Parser:declare(name: string, info)
	self.scopes[#self.scopes][name] = info
end
function Parser:lookup(name: string)
	for i = #self.scopes, 1, -1 do
		local s = self.scopes[i][name]
		if s then return s end
	end
	return nil
end
function Parser:pushScope()
	table.insert(self.scopes, {})
end
function Parser:popScope()
	table.remove(self.scopes)
end

-- Is the token at offset o the start of a type?
function Parser:isTypeAt(o: number): boolean
	local t = self:peek(o)
	if t.t ~= "id" then return false end
	return BASE_TYPES[t.v] ~= nil or QUALIFIERS[t.v] ~= nil or self.structs[t.v] ~= nil or t.v == "struct"
end

-- Parses a type; returns canonical type name ("int", "float", "struct:Name", ...)
function Parser:parseType()
	local line = self:peek().line
	local const = false
	local base = nil
	local sawUnsigned = false
	while true do
		local t = self:peek()
		if t.t ~= "id" then break end
		if t.v == "const" or t.v == "static" or t.v == "volatile" then
			if t.v == "const" then const = true end
			self.pos += 1
		elseif t.v == "unsigned" then
			sawUnsigned = true
			self.pos += 1
		elseif t.v == "signed" then
			self.pos += 1
		elseif t.v == "struct" then
			self.pos += 1
			local name = self:ident()
			if not self.structs[name] and not self:isOp("{") then fail(line, "Unknown struct " .. name) end
			base = "struct:" .. name
			break
		elseif self.structs[t.v] then
			self.pos += 1
			base = "struct:" .. t.v
			break
		elseif BASE_TYPES[t.v] then
			self.pos += 1
			base = BASE_TYPES[t.v]
			-- swallow "long long", "long int", "unsigned long" ...
			while self:peek().t == "id" and (self:peek().v == "long" or self:peek().v == "int") do
				self.pos += 1
			end
			break
		else
			break
		end
	end
	if not base then
		if sawUnsigned then
			base = "uint"
		else
			fail(line, "Expected a type")
		end
	end
	if sawUnsigned and base == "int" then base = "uint" end
	if self:isOp("*") or self:isOp("&") then fail(line, "Pointers and references are not supported in CLite (see PROGRAMMING_LANGUAGE.md)") end
	return base, const
end

----------------------------------------------------------------- program
function Parser:parseProgram()
	local prog = { k = "Program", globals = {}, funcs = {}, structs = self.structs, lang = "clite" }
	while self:peek().t ~= "eof" do
		if self:isId("struct") and self:peek(1).t == "id" and self:isOp("{", 2) then
			self:parseStructDef()
		elseif self:isTypeAt(0) then
			local save = self.pos
			local vtype, _const = self:parseType()
			local nameTok = self:peek()
			local name = self:ident()
			if self:isOp("(") then
				local f = self:parseFunction(vtype, name, nameTok.line)
				if f then
					if prog.funcs[name] and prog.funcs[name].body then fail(nameTok.line, "Function '" .. name .. "' defined twice") end
					prog.funcs[name] = f
				end
			else
				self.pos = save
				table.insert(prog.globals, self:parseDecl())
			end
		elseif self:isOp(";") then
			self.pos += 1 -- skip a stray top-level semicolon
		else
			local t = self:peek()
			fail(t.line, "Expected a declaration or function at top level, found '" .. tostring(t.v) .. "'")
		end
	end
	return prog
end

function Parser:parseStructDef()
	local line = self:peek().line
	self:expect("struct")
	local name = self:ident()
	self:expect("{")
	local fields = {}
	self.structs[name] = fields
	while not self:accept("}") do
		local ftype = self:parseType()
		repeat
			local fname = self:ident()
			local size = nil
			if self:accept("[") then
				size = self:parseExpr()
				self:expect("]")
			end
			table.insert(fields, { name = fname, type = ftype, size = size })
		until not self:accept(",")
		self:expect(";")
		if #fields > 32 then fail(line, "Struct has too many fields (max 32)") end
	end
	self:expect(";")
end

function Parser:parseFunction(rtype: string, name: string, line: number)
	self:expect("(")
	local params = {}
	self:pushScope()
	if not self:isOp(")") then
		if self:isId("void") and self:isOp(")", 1) then
			self.pos += 1
		else
			repeat
				local ptype = self:parseType()
				local pname = self:ident()
				local isArray = false
				if self:accept("[") then
					self:expect("]")
					isArray = true
				end
				table.insert(params, { name = pname, type = ptype, isArray = isArray })
				self:declare(pname, { float = ptype == "float", type = ptype })
			until not self:accept(",")
		end
	end
	self:expect(")")
	self.funcFloat[name] = rtype == "float"
	if self:accept(";") then
		self:popScope()
		return nil -- prototype
	end
	local body = self:parseBlock(true)
	self:popScope()
	return { k = "Func", name = name, params = params, body = body, rtype = rtype, line = line }
end

----------------------------------------------------------------- statements
function Parser:parseBlock(noScope: boolean?)
	local line = self:expect("{").line
	if not noScope then self:pushScope() end
	local body = {}
	while not self:accept("}") do
		if self:peek().t == "eof" then fail(line, "Missing '}' for block opened here") end
		table.insert(body, self:parseStmt())
	end
	if not noScope then self:popScope() end
	return { k = "Block", body = body, line = line }
end

function Parser:parseDecl()
	local line = self:peek().line
	local vtype, const = self:parseType()
	local names = {}
	repeat
		local name = self:ident()
		local d = { name = name }
		if self:accept("[") then
			if not self:isOp("]") then d.size = self:parseExpr() end
			self:expect("]")
			d.isArray = true
		end
		if self:accept("=") then
			if self:isOp("{") then
				d.list = self:parseInitList()
			else
				d.init = self:parseAssign()
			end
		end
		if d.isArray and not d.size and not d.list and vtype ~= "string" then fail(line, "Array '" .. name .. "' needs a size or an initialiser list") end
		self:declare(name, { float = vtype == "float", type = vtype, const = const })
		table.insert(names, d)
	until not self:accept(",")
	self:expect(";")
	return { k = "Var", vtype = vtype, const = const, names = names, line = line }
end

function Parser:parseInitList()
	self:expect("{")
	local items = {}
	if not self:isOp("}") then
		repeat
			if self:isOp("}") then break end
			if self:isOp("{") then
				table.insert(items, { k = "List", items = self:parseInitList(), line = self:peek().line })
			else
				table.insert(items, self:parseAssign())
			end
		until not self:accept(",")
	end
	self:expect("}")
	return items
end

function Parser:parseStmt()
	local t = self:peek()
	local line = t.line
	if self:isOp("{") then return self:parseBlock() end
	if self:accept(";") then return { k = "Block", body = {}, line = line } end
	if t.t == "id" then
		local v = t.v
		if v == "if" then
			self.pos += 1
			self:expect("(")
			local cond = self:parseExpr()
			self:expect(")")
			local thenS = self:parseStmt()
			local elseS = nil
			if self:accept("else") then elseS = self:parseStmt() end
			return { k = "If", cond = cond, thenS = thenS, elseS = elseS, line = line }
		elseif v == "while" then
			self.pos += 1
			self:expect("(")
			local cond = self:parseExpr()
			self:expect(")")
			return { k = "While", cond = cond, body = self:parseStmt(), line = line }
		elseif v == "do" then
			self.pos += 1
			local body = self:parseStmt()
			self:expect("while")
			self:expect("(")
			local cond = self:parseExpr()
			self:expect(")")
			self:expect(";")
			return { k = "DoWhile", cond = cond, body = body, line = line }
		elseif v == "for" then
			self.pos += 1
			self:expect("(")
			self:pushScope()
			local init = nil
			if self:accept(";") then
				init = nil
			elseif self:isTypeAt(0) then
				init = self:parseDecl()
			else
				init = { k = "Expr", e = self:parseExpr(), line = line }
				self:expect(";")
			end
			local cond = nil
			if not self:isOp(";") then cond = self:parseExpr() end
			self:expect(";")
			local step = nil
			if not self:isOp(")") then step = self:parseExpr() end
			self:expect(")")
			local body = self:parseStmt()
			self:popScope()
			return { k = "For", init = init, cond = cond, step = step, body = body, line = line }
		elseif v == "switch" then
			self.pos += 1
			self:expect("(")
			local e = self:parseExpr()
			self:expect(")")
			self:expect("{")
			local cases = {}
			local current = nil
			self:pushScope()
			while not self:accept("}") do
				if self:accept("case") then
					local val = self:parseTernary()
					self:expect(":")
					current = { values = { val }, body = {} }
					table.insert(cases, current)
				elseif self:accept("default") then
					self:expect(":")
					current = { default = true, body = {} }
					table.insert(cases, current)
				else
					if not current then fail(self:peek().line, "Statement before first 'case' in switch") end
					table.insert(current.body, self:parseStmt())
				end
			end
			self:popScope()
			return { k = "Switch", e = e, cases = cases, line = line }
		elseif v == "break" then
			self.pos += 1
			self:expect(";")
			return { k = "Break", line = line }
		elseif v == "continue" then
			self.pos += 1
			self:expect(";")
			return { k = "Continue", line = line }
		elseif v == "return" then
			self.pos += 1
			local e = nil
			if not self:isOp(";") then e = self:parseExpr() end
			self:expect(";")
			return { k = "Return", e = e, line = line }
		elseif v == "goto" then
			fail(line, "goto is not supported")
		elseif self:isTypeAt(0) and not (self:peek(1).t == "op" and self:peek(1).v == "(") then
			return self:parseDecl()
		end
	end
	local e = self:parseExpr()
	self:expect(";")
	return { k = "Expr", e = e, line = line }
end

----------------------------------------------------------------- expressions
local BIN_LEVELS = {
	{ "||" },
	{ "&&" },
	{ "|" },
	{ "^" },
	{ "&" },
	{ "==", "!=" },
	{ "<", ">", "<=", ">=" },
	{ "<<", ">>" },
	{ "+", "-" },
	{ "*", "/", "%" },
}
local ASSIGN_OPS = {
	["="] = true,
	["+="] = true,
	["-="] = true,
	["*="] = true,
	["/="] = true,
	["%="] = true,
	["&="] = true,
	["|="] = true,
	["^="] = true,
	["<<="] = true,
	[">>="] = true,
}

function Parser:parseExpr()
	local e = self:parseAssign()
	while self:isOp(",") and self.inForStep do
		self.pos += 1
		e = { k = "Seq", a = e, b = self:parseAssign(), line = e.line }
	end
	return e
end

function Parser:parseAssign()
	local lhs = self:parseTernary()
	local t = self:peek()
	if t.t == "op" and ASSIGN_OPS[t.v] then
		if lhs.k ~= "Name" and lhs.k ~= "Index" and lhs.k ~= "Member" then fail(t.line, "Left side of '" .. t.v .. "' is not assignable") end
		if lhs.k == "Name" then
			local info = self:lookup(lhs.name)
			if info and info.const then fail(t.line, "Cannot assign to const '" .. lhs.name .. "'") end
		end
		self.pos += 1
		local rhs = self:parseAssign()
		return { k = "Assign", op = t.v, target = lhs, value = rhs, line = t.line, float = lhs.float }
	end
	return lhs
end

function Parser:parseTernary()
	local c = self:parseBinary(1)
	if self:isOp("?") then
		local line = self:next().line
		local a = self:parseAssign()
		self:expect(":")
		local b = self:parseAssign()
		return { k = "Ternary", c = c, a = a, b = b, line = line, float = a.float or b.float }
	end
	return c
end

function Parser:parseBinary(level: number)
	if level > #BIN_LEVELS then return self:parseUnary() end
	local lhs = self:parseBinary(level + 1)
	while true do
		local t = self:peek()
		if t.t ~= "op" then break end
		local found = false
		for _, op in ipairs(BIN_LEVELS[level]) do
			if t.v == op then
				found = true
				break
			end
		end
		if not found then break end
		self.pos += 1
		local rhs = self:parseBinary(level + 1)
		if t.v == "&&" or t.v == "||" then
			lhs = { k = "Logical", op = t.v == "&&" and "and" or "or", a = lhs, b = rhs, line = t.line }
		else
			local isCmp = t.v == "==" or t.v == "!=" or t.v == "<" or t.v == ">" or t.v == "<=" or t.v == ">="
			lhs = { k = "Binary", op = t.v, a = lhs, b = rhs, line = t.line, float = (not isCmp) and (lhs.float or rhs.float) or false }
		end
	end
	return lhs
end

function Parser:parseUnary()
	local t = self:peek()
	if t.t == "op" then
		if t.v == "!" or t.v == "-" or t.v == "~" or t.v == "+" then
			self.pos += 1
			local e = self:parseUnary()
			return { k = "Unary", op = t.v == "!" and "not" or t.v, e = e, line = t.line, float = e.float and t.v ~= "!" }
		elseif t.v == "++" or t.v == "--" then
			self.pos += 1
			local e = self:parseUnary()
			return { k = "IncDec", op = t.v, prefix = true, target = e, line = t.line }
		elseif t.v == "(" and self:isTypeAt(1) then
			-- cast
			self.pos += 1
			local ctype = self:parseType()
			self:expect(")")
			local e = self:parseUnary()
			return { k = "Cast", ctype = ctype, e = e, line = t.line, float = ctype == "float" }
		elseif t.v == "&" or t.v == "*" then
			fail(t.line, "Pointers are not supported in CLite")
		end
	end
	return self:parsePostfix()
end

function Parser:parsePostfix()
	local e = self:parsePrimary()
	while true do
		local t = self:peek()
		if t.t ~= "op" then break end
		if t.v == "(" then
			self.pos += 1
			local args = {}
			if not self:isOp(")") then
				repeat
					table.insert(args, self:parseAssign())
				until not self:accept(",")
			end
			self:expect(")")
			local float = false
			if e.k == "Name" then
				float = FLOAT_NATIVES[e.name] or self.funcFloat[e.name] or false
			elseif e.k == "Member" and e.obj.k == "Name" then
				float = FLOAT_MEMBERS[e.obj.name .. "." .. e.name] or false
			end
			e = { k = "Call", callee = e, args = args, line = t.line, float = float }
		elseif t.v == "[" then
			self.pos += 1
			local idx = self:parseExpr()
			self:expect("]")
			e = { k = "Index", obj = e, idx = idx, line = t.line, float = e.float }
		elseif t.v == "." or t.v == "->" then
			self.pos += 1
			local name = self:ident()
			e = { k = "Member", obj = e, name = name, line = t.line }
		elseif t.v == "++" or t.v == "--" then
			self.pos += 1
			e = { k = "IncDec", op = t.v, prefix = false, target = e, line = t.line }
		else
			break
		end
	end
	return e
end

function Parser:parsePrimary()
	local t = self:next()
	if t.t == "num" then
		return { k = "Num", v = t.v, float = t.float, line = t.line }
	elseif t.t == "str" then
		local s = t.v
		-- adjacent string literals concatenate
		while self:peek().t == "str" do
			s ..= self:next().v
		end
		return { k = "Str", v = s, line = t.line }
	elseif t.t == "id" then
		if t.v == "true" then return { k = "Bool", v = true, line = t.line } end
		if t.v == "false" then return { k = "Bool", v = false, line = t.line } end
		if t.v == "String" and self:isOp("(") then return { k = "Name", name = "String", line = t.line } end
		local info = self:lookup(t.v)
		return { k = "Name", name = t.v, line = t.line, float = info and info.float or false }
	elseif t.t == "op" and t.v == "(" then
		local e = self:parseExpr()
		self:expect(")")
		return e
	end
	fail(t.line, "Unexpected " .. (t.v ~= nil and ("'" .. tostring(t.v) .. "'") or t.t))
end

----------------------------------------------------------------- entry point
-- Returns program AST or nil, { line, msg }
function Parser.Parse(src: string)
	local ok, res = pcall(function()
		local p = Parser.new(src)
		return p:parseProgram()
	end)
	if ok then return res, nil end
	if typeof(res) == "table" then return nil, res end
	return nil, { line = 0, msg = "Internal parser error: " .. tostring(res) }
end

return Parser
