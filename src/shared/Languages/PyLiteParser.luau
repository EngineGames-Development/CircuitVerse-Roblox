-- CircuitVerse PyLite parser: a small, indentation-based, Python-inspired language used by the
-- Volta Pi single-board computer. It produces the same AST as CLite, so both languages share
-- one sandboxed interpreter (Languages/Runtime).
-- Supported: def (with recursion and default-free params), if/elif/else, while, for x in <iterable>,
-- break/continue/pass/return, try/except/finally, global, import/from-import (only of built-in
-- modules), lists, dicts, indexing, f-strings with {expr} and {expr:.Nf}, ternary expressions,
-- chained comparisons, and/or/not, in / not in, ** and //.
-- Not supported: classes, lambdas, generators, slicing with steps, *args, decorators, with-blocks.

local Lexer = require(script.Parent.Lexer)

local Parser = {}
Parser.__index = Parser

local function fail(line: number, msg: string): never
	error({ line = line, msg = msg }, 0)
end

function Parser.new(src: string, toks)
	local self = setmetatable({}, Parser)
	self.toks = toks or Lexer.Tokenize(src, "py")
	self.pos = 1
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
function Parser:isOp(v: string): boolean
	local t = self:peek()
	return t.t == "op" and t.v == v
end
function Parser:isKw(v: string): boolean
	local t = self:peek()
	return t.t == "id" and t.v == v
end
function Parser:accept(v: string): boolean
	local t = self:peek()
	if (t.t == "op" or t.t == "id") and t.v == v then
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
	fail(t.line, "Expected '" .. v .. "' but found " .. (t.v ~= nil and ("'" .. tostring(t.v) .. "'") or (t.t == "nl" and "end of line" or t.t)))
end
function Parser:expectNl()
	local t = self:peek()
	if t.t == "nl" then
		self.pos += 1
		return
	end
	if t.t == "eof" or t.t == "dedent" then return end
	fail(t.line, "Expected end of line, found '" .. tostring(t.v) .. "'")
end
function Parser:ident(): string
	local t = self:next()
	if t.t ~= "id" then fail(t.line, "Expected a name") end
	return t.v
end

local KEYWORDS = {
	["if"] = true,
	["elif"] = true,
	["else"] = true,
	["while"] = true,
	["for"] = true,
	["in"] = true,
	["def"] = true,
	["return"] = true,
	["break"] = true,
	["continue"] = true,
	["pass"] = true,
	["and"] = true,
	["or"] = true,
	["not"] = true,
	["import"] = true,
	["from"] = true,
	["as"] = true,
	["global"] = true,
	["try"] = true,
	["except"] = true,
	["finally"] = true,
	["True"] = true,
	["False"] = true,
	["None"] = true,
	["class"] = true,
	["lambda"] = true,
	["with"] = true,
	["yield"] = true,
}

function Parser:parseProgram()
	local prog = { k = "Program", globals = {}, funcs = {}, structs = {}, lang = "pylite", imports = {} }
	self.prog = prog
	while self:peek().t ~= "eof" do
		if self:peek().t == "nl" then
			self.pos += 1
		else
			local s = self:parseStmt()
			if s then table.insert(prog.globals, s) end
		end
	end
	return prog
end

function Parser:parseSuite()
	local line = self:peek().line
	self:expect(":")
	if self:peek().t ~= "nl" then
		-- single-line suite: if x: y = 1
		local s = self:parseSimple()
		self:expectNl()
		return { k = "Block", body = { s }, line = line }
	end
	self.pos += 1
	if self:peek().t ~= "indent" then fail(self:peek().line, "Expected an indented block") end
	self.pos += 1
	local body = {}
	while self:peek().t ~= "dedent" and self:peek().t ~= "eof" do
		if self:peek().t == "nl" then
			self.pos += 1
		else
			local s = self:parseStmt()
			if s then table.insert(body, s) end
		end
	end
	if self:peek().t == "dedent" then
		self.pos += 1
	end
	return { k = "Block", body = body, line = line }
end

function Parser:parseStmt()
	local t = self:peek()
	local line = t.line
	if t.t == "indent" then fail(line, "Unexpected indentation") end
	if t.t == "id" then
		local v = t.v
		if v == "def" then
			self.pos += 1
			local name = self:ident()
			self:expect("(")
			local params = {}
			if not self:isOp(")") then
				repeat
					if self:isOp(")") then break end
					table.insert(params, { name = self:ident(), type = "any" })
				until not self:accept(",")
			end
			self:expect(")")
			local body = self:parseSuite()
			self.prog.funcs[name] = { k = "Func", name = name, params = params, body = body, rtype = "any", line = line }
			return nil
		elseif v == "if" then
			self.pos += 1
			local cond = self:parseExpr()
			local thenS = self:parseSuite()
			local node = { k = "If", cond = cond, thenS = thenS, line = line }
			local tail = node
			while self:isKw("elif") do
				local l2 = self:next().line
				local c2 = self:parseExpr()
				local s2 = self:parseSuite()
				local n2 = { k = "If", cond = c2, thenS = s2, line = l2 }
				tail.elseS = n2
				tail = n2
			end
			if self:accept("else") then tail.elseS = self:parseSuite() end
			return node
		elseif v == "while" then
			self.pos += 1
			local cond = self:parseExpr()
			return { k = "While", cond = cond, body = self:parseSuite(), line = line }
		elseif v == "for" then
			self.pos += 1
			local var = self:ident()
			local var2 = nil
			if self:accept(",") then var2 = self:ident() end
			self:expect("in")
			local iter = self:parseExpr()
			return { k = "ForIn", var = var, var2 = var2, iter = iter, body = self:parseSuite(), line = line }
		elseif v == "try" then
			self.pos += 1
			local body = self:parseSuite()
			local handler, errName, finally = nil, nil, nil
			if self:accept("except") then
				if not self:isOp(":") then
					self:ident() -- exception class name (all errors are caught)
					if self:accept("as") then errName = self:ident() end
				end
				handler = self:parseSuite()
			end
			if self:accept("finally") then finally = self:parseSuite() end
			if not handler and not finally then fail(line, "try needs an except or finally block") end
			return { k = "Try", body = body, handler = handler, errName = errName, finally = finally, line = line }
		elseif v == "class" or v == "lambda" or v == "with" or v == "yield" then
			fail(line, "'" .. v .. "' is not supported in PyLite")
		end
	end
	local s = self:parseSimple()
	self:expectNl()
	return s
end

function Parser:parseSimple()
	local t = self:peek()
	local line = t.line
	if t.t == "id" then
		local v = t.v
		if v == "pass" then
			self.pos += 1
			return { k = "Block", body = {}, line = line }
		end
		if v == "break" then
			self.pos += 1
			return { k = "Break", line = line }
		end
		if v == "continue" then
			self.pos += 1
			return { k = "Continue", line = line }
		end
		if v == "return" then
			self.pos += 1
			local e = nil
			if self:peek().t ~= "nl" and self:peek().t ~= "eof" then e = self:parseExpr() end
			return { k = "Return", e = e, line = line }
		end
		if v == "global" then
			self.pos += 1
			local names = {}
			repeat
				table.insert(names, self:ident())
			until not self:accept(",")
			return { k = "Global", names = names, line = line }
		end
		if v == "import" then
			self.pos += 1
			repeat
				local mod = self:ident()
				while self:accept(".") do
					mod ..= "." .. self:ident()
				end
				local alias = mod
				if self:accept("as") then alias = self:ident() end
				table.insert(self.prog.imports, { mod = mod, alias = alias, line = line })
			until not self:accept(",")
			return { k = "Block", body = {}, line = line }
		end
		if v == "from" then
			self.pos += 1
			local mod = self:ident()
			while self:accept(".") do
				mod ..= "." .. self:ident()
			end
			self:expect("import")
			local names = {}
			if self:accept("*") then
				names = "*"
			else
				repeat
					table.insert(names, self:ident())
				until not self:accept(",")
			end
			table.insert(self.prog.imports, { mod = mod, from = names, line = line })
			return { k = "Block", body = {}, line = line }
		end
	end
	local e = self:parseExpr()
	local op = self:peek()
	if op.t == "op" and (op.v == "=" or op.v == "+=" or op.v == "-=" or op.v == "*=" or op.v == "/=" or op.v == "%=" or op.v == "//=" or op.v == "**=") then
		if e.k ~= "Name" and e.k ~= "Index" and e.k ~= "Member" and e.k ~= "Tuple" then fail(op.line, "Cannot assign to this expression") end
		self.pos += 1
		local value = self:parseExpr()
		if e.k == "Tuple" then
			if op.v ~= "=" then fail(op.line, "Augmented assignment to a tuple is not supported") end
			return { k = "Unpack", targets = e.items, value = value, line = op.line }
		end
		-- chained assignment a = b = 0
		local node = { k = "Assign", op = op.v, target = e, value = value, line = op.line }
		while self:isOp("=") do
			self.pos += 1
			local v2 = self:parseExpr()
			node = { k = "Assign", op = "=", target = e, value = { k = "Assign", op = "=", target = value, value = v2, line = op.line }, line = op.line }
		end
		return { k = "Expr", e = node, line = line }
	end
	return { k = "Expr", e = e, line = line }
end

----------------------------------------------------------------- expressions
function Parser:parseExpr()
	local first = self:parseTernary()
	if self:isOp(",") and self.allowTuple ~= false then
		local items = { first }
		while self:accept(",") do
			if self:peek().t == "nl" or self:isOp("=") then break end
			table.insert(items, self:parseTernary())
		end
		return { k = "Tuple", items = items, line = first.line }
	end
	return first
end

function Parser:parseTernary()
	local a = self:parseOr()
	if self:isKw("if") then
		local line = self:next().line
		local c = self:parseOr()
		self:expect("else")
		local b = self:parseTernary()
		return { k = "Ternary", c = c, a = a, b = b, line = line }
	end
	return a
end

function Parser:parseOr()
	local a = self:parseAnd()
	while self:isKw("or") do
		local line = self:next().line
		a = { k = "Logical", op = "or", a = a, b = self:parseAnd(), line = line, py = true }
	end
	return a
end

function Parser:parseAnd()
	local a = self:parseNot()
	while self:isKw("and") do
		local line = self:next().line
		a = { k = "Logical", op = "and", a = a, b = self:parseNot(), line = line, py = true }
	end
	return a
end

function Parser:parseNot()
	if self:isKw("not") then
		local line = self:next().line
		return { k = "Unary", op = "not", e = self:parseNot(), line = line }
	end
	return self:parseCompare()
end

local CMP = { ["<"] = true, [">"] = true, ["=="] = true, ["!="] = true, ["<="] = true, [">="] = true }
function Parser:parseCompare()
	local a = self:parseBitOr()
	local chain = nil
	while true do
		local t = self:peek()
		local op = nil
		if t.t == "op" and CMP[t.v] then
			op = t.v
			self.pos += 1
		elseif t.t == "id" and t.v == "in" then
			op = "in"
			self.pos += 1
		elseif t.t == "id" and t.v == "not" and self:peek(1).t == "id" and self:peek(1).v == "in" then
			op = "notin"
			self.pos += 2
		end
		if not op then break end
		local b = self:parseBitOr()
		local cmp = { k = "Binary", op = op, a = chain and chain.b or a, b = b, line = t.line }
		if chain then
			a = { k = "Logical", op = "and", a = a, b = cmp, line = t.line, py = true }
		else
			a = cmp
		end
		chain = cmp
	end
	return a
end

local LEVELS = { { "|" }, { "^" }, { "&" }, { "<<", ">>" }, { "+", "-" }, { "*", "/", "//", "%" } }
function Parser:parseBitOr()
	return self:parseLevel(1)
end
function Parser:parseLevel(level: number)
	if level > #LEVELS then return self:parseUnary() end
	local a = self:parseLevel(level + 1)
	while true do
		local t = self:peek()
		if t.t ~= "op" then break end
		local hit = false
		for _, op in ipairs(LEVELS[level]) do
			if op == t.v then
				hit = true
				break
			end
		end
		if not hit then break end
		self.pos += 1
		a = { k = "Binary", op = t.v, a = a, b = self:parseLevel(level + 1), line = t.line, py = true }
	end
	return a
end

function Parser:parseUnary()
	local t = self:peek()
	if t.t == "op" and (t.v == "-" or t.v == "+" or t.v == "~") then
		self.pos += 1
		return { k = "Unary", op = t.v, e = self:parseUnary(), line = t.line }
	end
	return self:parsePower()
end

function Parser:parsePower()
	local a = self:parsePostfix()
	if self:isOp("**") then
		local line = self:next().line
		return { k = "Binary", op = "**", a = a, b = self:parseUnary(), line = line, py = true }
	end
	return a
end

function Parser:parseArgs(close: string)
	local args = {}
	local saved = self.allowTuple
	self.allowTuple = false
	if not self:isOp(close) then
		repeat
			if self:isOp(close) then break end
			table.insert(args, self:parseTernary())
		until not self:accept(",")
	end
	self.allowTuple = saved
	self:expect(close)
	return args
end

function Parser:parsePostfix()
	local e = self:parseAtom()
	while true do
		local t = self:peek()
		if t.t ~= "op" then break end
		if t.v == "(" then
			self.pos += 1
			e = { k = "Call", callee = e, args = self:parseArgs(")"), line = t.line }
		elseif t.v == "[" then
			self.pos += 1
			local saved = self.allowTuple
			self.allowTuple = false
			local idx = nil
			if not self:isOp(":") then idx = self:parseTernary() end
			if self:accept(":") then
				local hi = nil
				if not self:isOp("]") then hi = self:parseTernary() end
				self:expect("]")
				self.allowTuple = saved
				e = { k = "Slice", obj = e, lo = idx, hi = hi, line = t.line }
			else
				self:expect("]")
				self.allowTuple = saved
				e = { k = "Index", obj = e, idx = idx, line = t.line }
			end
		elseif t.v == "." then
			self.pos += 1
			e = { k = "Member", obj = e, name = self:ident(), line = t.line }
		else
			break
		end
	end
	return e
end

local function parseFString(s: string, line: number)
	-- split f"a {x} b {y:.2f}" into parts
	local parts = {}
	local i = 1
	local buf = {}
	while i <= #s do
		local ch = string.sub(s, i, i)
		if ch == "{" and string.sub(s, i + 1, i + 1) == "{" then
			table.insert(buf, "{")
			i += 2
		elseif ch == "}" and string.sub(s, i + 1, i + 1) == "}" then
			table.insert(buf, "}")
			i += 2
		elseif ch == "{" then
			if #buf > 0 then
				table.insert(parts, { k = "Str", v = table.concat(buf), line = line })
				buf = {}
			end
			local e = string.find(s, "}", i, true)
			if not e then fail(line, "Unclosed '{' in f-string") end
			local inner = string.sub(s, i + 1, (e :: number) - 1)
			local exprSrc, spec = string.match(inner, "^(.-):([^:]*)$")
			if not exprSrc then exprSrc = inner end
			local toks = Lexer.Tokenize(exprSrc, "py")
			local p = Parser.new("", toks)
			p.prog = { funcs = {}, imports = {} }
			local expr = p:parseTernary()
			table.insert(parts, { k = "Format", e = expr, spec = spec, line = line })
			i = (e :: number) + 1
		else
			table.insert(buf, ch)
			i += 1
		end
	end
	if #buf > 0 then table.insert(parts, { k = "Str", v = table.concat(buf), line = line }) end
	return { k = "FString", parts = parts, line = line }
end

function Parser:parseAtom()
	local t = self:next()
	if t.t == "num" then return { k = "Num", v = t.v, float = t.float, line = t.line } end
	if t.t == "str" then
		local s = t.v
		while self:peek().t == "str" do
			s ..= self:next().v
		end
		return { k = "Str", v = s, line = t.line }
	end
	if t.t == "fstr" then return parseFString(t.v, t.line) end
	if t.t == "id" then
		if t.v == "True" then return { k = "Bool", v = true, line = t.line } end
		if t.v == "False" then return { k = "Bool", v = false, line = t.line } end
		if t.v == "None" then return { k = "Nil", line = t.line } end
		if KEYWORDS[t.v] then fail(t.line, "Unexpected keyword '" .. t.v .. "'") end
		return { k = "Name", name = t.v, line = t.line }
	end
	if t.t == "op" then
		if t.v == "(" then
			if self:accept(")") then return { k = "Tuple", items = {}, line = t.line } end
			local saved = self.allowTuple
			self.allowTuple = true
			local e = self:parseExpr()
			self.allowTuple = saved
			self:expect(")")
			return e
		elseif t.v == "[" then
			return { k = "List", items = self:parseArgs("]"), line = t.line }
		elseif t.v == "{" then
			local keys, vals = {}, {}
			local saved = self.allowTuple
			self.allowTuple = false
			if not self:isOp("}") then
				repeat
					if self:isOp("}") then break end
					table.insert(keys, self:parseTernary())
					self:expect(":")
					table.insert(vals, self:parseTernary())
				until not self:accept(",")
			end
			self.allowTuple = saved
			self:expect("}")
			return { k = "Dict", keys = keys, vals = vals, line = t.line }
		end
	end
	if t.t == "nl" then fail(t.line, "Unexpected end of line") end
	fail(t.line, "Unexpected " .. (t.v ~= nil and ("'" .. tostring(t.v) .. "'") or t.t))
end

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
