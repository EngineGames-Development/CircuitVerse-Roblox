-- CircuitVerse VeriLite: a restricted, Verilog-inspired HDL with a parser, elaborator and an
-- event-driven simulator. It is the single digital-logic engine of the game: the FPGA lab runs
-- player HDL on it, and the logic-gate editor and CPU builder compile their graphs to VeriLite.
--
-- Supported subset (see FPGA_SYSTEM.md for the full list):
--   module/endmodule with ANSI or classic port lists, input/output [msb:lsb], wire, reg, integer,
--   parameter/localparam, memories (reg [7:0] mem [0:15]), assign, always @(posedge/negedge ...),
--   always @(*) / @(a or b), always #N, initial (testbenches with #delays, $display, $finish),
--   begin/end, if/else, case/endcase with default, for loops, blocking (=) and non-blocking (<=)
--   assignments, bit/part selects, concatenation/replication, sized literals (4'b1010, 8'hFF),
--   all unary/binary/reduction/logical operators and ?:, module instances (named or positional
--   ports, #(.P(v)) parameter overrides), flattened at elaboration.
-- NOT supported: signed arithmetic, x/z values (read as 0), widths above 32 bits, tasks/functions,
-- generate blocks, SystemVerilog constructs, real synthesis. Synthesis numbers are estimates.

local VL = {}

local MAXW = 32

local function fail(line: number, msg: string): never
	error({ line = line, msg = msg }, 0)
end

local function mask(w: number): number
	if w >= 32 then return 0xFFFFFFFF end
	return 2 ^ w - 1
end
local function trunc(v: number, w: number): number
	if w >= 32 then return v % 4294967296 end
	return v % (2 ^ w)
end
VL.Trunc = trunc

----------------------------------------------------------------- lexer
local OPS = {
	"<<<",
	">>>",
	"===",
	"!==",
	"<=",
	">=",
	"==",
	"!=",
	"&&",
	"||",
	"<<",
	">>",
	"~&",
	"~|",
	"~^",
	"^~",
	"**",
	"+:",
	"-:",
	"+",
	"-",
	"*",
	"/",
	"%",
	"=",
	"<",
	">",
	"!",
	"~",
	"&",
	"|",
	"^",
	"?",
	":",
	";",
	",",
	".",
	"(",
	")",
	"[",
	"]",
	"{",
	"}",
	"@",
	"#",
}

local function tokenize(src: string)
	if #src > 20000 then fail(1, "Design too long") end
	local toks = {}
	local i, line, n = 1, 1, #src
	local function push(t, v, extra)
		local tok = { t = t, v = v, line = line }
		if extra then
			for k, x in pairs(extra) do
				tok[k] = x
			end
		end
		table.insert(toks, tok)
		if #toks > 10000 then fail(line, "Design has too many tokens") end
	end
	while i <= n do
		local ch = string.sub(src, i, i)
		if ch == "\n" then
			line += 1
			i += 1
		elseif string.match(ch, "%s") then
			i += 1
		elseif string.sub(src, i, i + 1) == "//" then
			i = (string.find(src, "\n", i, true) or n + 1)
		elseif string.sub(src, i, i + 1) == "/*" then
			local e = string.find(src, "*/", i + 2, true)
			if not e then fail(line, "Unterminated comment") end
			for _ in string.gmatch(string.sub(src, i, e), "\n") do
				line += 1
			end
			i = (e :: number) + 2
		elseif ch == "`" then
			-- `timescale / `define lines are ignored
			i = (string.find(src, "\n", i, true) or n + 1)
		elseif ch == '"' then
			local e = string.find(src, '"', i + 1, true)
			if not e then fail(line, "Unterminated string") end
			push("str", string.sub(src, i + 1, (e :: number) - 1))
			i = (e :: number) + 1
		elseif string.match(ch, "%d") or (ch == "'" and string.match(string.sub(src, i + 1, i + 1), "[bBhHdDoOsS]")) then
			-- sized literal  4'b1010  /  'hFF  /  plain decimal
			local size, j = string.match(src, "^(%d*)()", i)
			local width = (size ~= "") and tonumber(size) or nil
			if string.sub(src, j, j) == "'" then
				local base = string.lower(string.sub(src, j + 1, j + 1))
				local k = j + 2
				if base == "s" then
					base = string.lower(string.sub(src, j + 2, j + 2))
					k = j + 3
				end
				local digits = string.match(src, "^[%w_%?]+", k)
				if not digits then fail(line, "Bad number literal") end
				local clean = string.gsub(string.lower(digits), "_", "")
				clean = string.gsub(clean, "[xz%?]", "0") -- x/z are not modelled
				local radix = ({ b = 2, h = 16, d = 10, o = 8 })[base]
				if not radix then fail(line, "Unknown number base '" .. base .. "'") end
				local v = tonumber(clean, radix)
				if not v then fail(line, "Bad digits for base " .. base .. ": " .. digits) end
				local w = width or 32
				if w > MAXW then fail(line, "Widths above 32 bits are not supported") end
				push("num", trunc(v, w), { width = w, sized = width ~= nil })
				i = k + #digits
			else
				local d = string.match(src, "^[%d_]+", i)
				push("num", tonumber((string.gsub(d, "_", ""))), { width = 32, sized = false })
				i += #d
			end
		elseif string.match(ch, "[%a_%$]") then
			local id = string.match(src, "^[%a_%$][%w_%$]*", i)
			push("id", id)
			i += #id
		else
			local m = nil
			for _, op in ipairs(OPS) do
				if string.sub(src, i, i + #op - 1) == op then
					m = op
					break
				end
			end
			if not m then fail(line, "Unexpected character '" .. ch .. "'") end
			push("op", m)
			i += #m
		end
	end
	push("eof", nil)
	return toks
end
VL.Tokenize = tokenize

----------------------------------------------------------------- parser
local P = {}
P.__index = P

function P:peek(o)
	return self.toks[self.pos + (o or 0)]
end
function P:next()
	local t = self.toks[self.pos]
	self.pos += 1
	return t
end
function P:is(v, o)
	local t = self:peek(o)
	return (t.t == "op" or t.t == "id") and t.v == v
end
function P:accept(v)
	if self:is(v) then
		self.pos += 1
		return true
	end
	return false
end
function P:expect(v)
	if self:is(v) then return self:next() end
	local t = self:peek()
	fail(t.line, "Expected '" .. v .. "' but found " .. (t.v and ("'" .. tostring(t.v) .. "'") or t.t))
end
function P:ident()
	local t = self:next()
	if t.t ~= "id" then fail(t.line, "Expected a name, found " .. tostring(t.v or t.t)) end
	return t.v
end

local KEYWORDS = {
	module = true,
	endmodule = true,
	input = true,
	output = true,
	inout = true,
	wire = true,
	reg = true,
	integer = true,
	assign = true,
	always = true,
	initial = true,
	begin = true,
	["end"] = true,
	["if"] = true,
	["else"] = true,
	case = true,
	casez = true,
	casex = true,
	endcase = true,
	default = true,
	["for"] = true,
	posedge = true,
	negedge = true,
	["or"] = true,
	parameter = true,
	localparam = true,
	logic = true,
}

function P:parseRange()
	-- [msb:lsb] -> returns expressions
	if not self:accept("[") then return nil end
	local msb = self:parseExpr()
	self:expect(":")
	local lsb = self:parseExpr()
	self:expect("]")
	return { msb = msb, lsb = lsb }
end

function P:parseModule()
	local line = self:expect("module").line
	local m = { name = self:ident(), line = line, decls = {}, portOrder = {}, assigns = {}, always = {}, initials = {}, instances = {}, params = {} }
	if self:accept("#") then
		self:expect("(")
		repeat
			self:accept("parameter")
			local pname = self:ident()
			self:expect("=")
			table.insert(m.params, { name = pname, expr = self:parseExpr(), line = line })
		until not self:accept(",")
		self:expect(")")
	end
	if self:accept("(") then
		if not self:is(")") then
			local dir, kind, range = nil, nil, nil
			repeat
				local t = self:peek()
				if self:is("input") or self:is("output") or self:is("inout") then
					dir = self:next().v
					if dir == "inout" then fail(t.line, "inout ports are not supported") end
					kind = "wire"
					range = nil
					if self:accept("reg") or self:accept("logic") then
						kind = "reg"
					else
						self:accept("wire")
					end
					range = self:parseRange()
				end
				local name = self:ident()
				table.insert(m.portOrder, name)
				if dir then table.insert(m.decls, { name = name, dir = dir, kind = kind, range = range, line = t.line }) end
			until not self:accept(",")
		end
		self:expect(")")
	end
	self:expect(";")
	while not self:is("endmodule") do
		if self:peek().t == "eof" then fail(line, "Missing endmodule for module " .. m.name) end
		self:parseItem(m)
	end
	self:expect("endmodule")
	return m
end

function P:parseItem(m)
	local t = self:peek()
	local line = t.line
	if self:is("input") or self:is("output") or self:is("wire") or self:is("reg") or self:is("integer") or self:is("logic") then
		local first = self:next().v
		local dir = (first == "input" or first == "output") and first or nil
		local kind = (first == "reg" or first == "integer" or first == "logic") and "reg" or "wire"
		if dir then
			if self:accept("reg") or self:accept("logic") then
				kind = "reg"
			else
				self:accept("wire")
			end
		end
		local range = self:parseRange()
		if first == "integer" then range = { msb = { k = "num", v = 31, w = 32 }, lsb = { k = "num", v = 0, w = 32 } } end
		repeat
			local name = self:ident()
			local d = { name = name, dir = dir, kind = kind, range = range, line = line }
			if self:accept("[") then
				d.memLo = self:parseExpr()
				self:expect(":")
				d.memHi = self:parseExpr()
				self:expect("]")
			end
			if self:accept("=") then
				-- wire w = expr;  => continuous assignment
				local e = self:parseExpr()
				table.insert(m.assigns, { lhs = { k = "id", name = name, line = line }, rhs = e, line = line })
			end
			table.insert(m.decls, d)
		until not self:accept(",")
		self:expect(";")
	elseif self:is("parameter") or self:is("localparam") then
		self:next()
		self:parseRange()
		repeat
			local pname = self:ident()
			self:expect("=")
			table.insert(m.params, { name = pname, expr = self:parseExpr(), line = line, localp = true })
		until not self:accept(",")
		self:expect(";")
	elseif self:accept("assign") then
		repeat
			local lhs = self:parseLhs()
			self:expect("=")
			table.insert(m.assigns, { lhs = lhs, rhs = self:parseExpr(), line = line })
		until not self:accept(",")
		self:expect(";")
	elseif self:accept("always") or self:accept("always_ff") or self:accept("always_comb") then
		local blk = { line = line }
		if self:accept("@") then
			if self:accept("*") then
				blk.kind = "comb"
			else
				self:expect("(")
				if self:accept("*") then
					blk.kind = "comb"
				else
					blk.sens = {}
					repeat
						local edge = "any"
						if self:accept("posedge") then
							edge = "pos"
						elseif self:accept("negedge") then
							edge = "neg"
						end
						table.insert(blk.sens, { edge = edge, name = self:ident() })
					until not (self:accept("or") or self:accept(","))
					local anyEdge = false
					for _, s in ipairs(blk.sens) do
						if s.edge ~= "any" then anyEdge = true end
					end
					blk.kind = anyEdge and "edge" or "comb"
				end
				self:expect(")")
			end
		elseif self:is("#") then
			blk.kind = "process"
		else
			blk.kind = "comb"
		end
		blk.body = self:parseStmt()
		table.insert(m.always, blk)
	elseif self:accept("initial") then
		table.insert(m.initials, { body = self:parseStmt(), line = line })
	elseif t.t == "id" and not KEYWORDS[t.v] then
		-- module instance:  child #(.P(1)) name ( .a(x), .b(y) );
		local modName = self:ident()
		local inst = { module = modName, line = line, params = {}, conns = {}, positional = {} }
		if self:accept("#") then
			self:expect("(")
			repeat
				if self:accept(".") then
					local pn = self:ident()
					self:expect("(")
					inst.params[pn] = self:parseExpr()
					self:expect(")")
				else
					table.insert(inst.params, self:parseExpr())
				end
			until not self:accept(",")
			self:expect(")")
		end
		inst.name = self:ident()
		self:expect("(")
		if not self:is(")") then
			repeat
				if self:accept(".") then
					local pn = self:ident()
					self:expect("(")
					inst.conns[pn] = (not self:is(")")) and self:parseExpr() or false
					self:expect(")")
				else
					table.insert(inst.positional, self:parseExpr())
				end
			until not self:accept(",")
		end
		self:expect(")")
		self:expect(";")
		table.insert(m.instances, inst)
	else
		fail(line, "Unexpected '" .. tostring(t.v) .. "' in module body")
	end
end

function P:parseLhs()
	local line = self:peek().line
	if self:accept("{") then
		local parts = {}
		repeat
			table.insert(parts, self:parseLhs())
		until not self:accept(",")
		self:expect("}")
		return { k = "concat", parts = parts, line = line }
	end
	local name = self:ident()
	local node = { k = "id", name = name, line = line }
	if self:accept("[") then
		local a = self:parseExpr()
		if self:accept(":") then
			local b = self:parseExpr()
			self:expect("]")
			return { k = "part", name = name, msb = a, lsb = b, line = line }
		end
		self:expect("]")
		node = { k = "bit", name = name, idx = a, line = line }
		if self:is("[") then
			-- mem[i][b]
			self:next()
			local b = self:parseExpr()
			self:expect("]")
			return { k = "membit", name = name, idx = a, bit = b, line = line }
		end
	end
	return node
end

function P:parseStmt()
	local t = self:peek()
	local line = t.line
	if self:accept("begin") then
		if self:accept(":") then self:ident() end
		local body = {}
		while not self:accept("end") do
			if self:peek().t == "eof" then fail(line, "Missing 'end' for 'begin'") end
			table.insert(body, self:parseStmt())
		end
		return { k = "block", body = body, line = line }
	elseif self:accept("if") then
		self:expect("(")
		local c = self:parseExpr()
		self:expect(")")
		local a = self:parseStmt()
		local b = nil
		if self:accept("else") then b = self:parseStmt() end
		return { k = "if", c = c, a = a, b = b, line = line }
	elseif self:is("case") or self:is("casez") or self:is("casex") then
		self:next()
		self:expect("(")
		local e = self:parseExpr()
		self:expect(")")
		local items, default = {}, nil
		while not self:accept("endcase") do
			if self:peek().t == "eof" then fail(line, "Missing endcase") end
			if self:accept("default") then
				self:accept(":")
				default = self:parseStmt()
			else
				local vals = {}
				repeat
					table.insert(vals, self:parseExpr())
				until not self:accept(",")
				self:expect(":")
				table.insert(items, { vals = vals, stmt = self:parseStmt() })
			end
		end
		return { k = "case", e = e, items = items, default = default, line = line }
	elseif self:accept("for") then
		self:expect("(")
		local initL = self:parseLhs()
		self:expect("=")
		local initE = self:parseExpr()
		self:expect(";")
		local cond = self:parseExpr()
		self:expect(";")
		local stepL = self:parseLhs()
		self:expect("=")
		local stepE = self:parseExpr()
		self:expect(")")
		return { k = "for", init = { lhs = initL, rhs = initE }, cond = cond, step = { lhs = stepL, rhs = stepE }, body = self:parseStmt(), line = line }
	elseif self:accept("#") then
		local amount = self:parsePrimary()
		local s = nil
		if not self:accept(";") then s = self:parseStmt() end
		return { k = "delay", amount = amount, stmt = s, line = line }
	elseif t.t == "id" and (t.v == "$display" or t.v == "$monitor" or t.v == "$write") then
		self:next()
		local args = {}
		if self:accept("(") then
			if not self:is(")") then
				repeat
					if self:peek().t == "str" then
						table.insert(args, { k = "str", v = self:next().v })
					else
						table.insert(args, self:parseExpr())
					end
				until not self:accept(",")
			end
			self:expect(")")
		end
		self:expect(";")
		return { k = "display", args = args, line = line }
	elseif t.t == "id" and (t.v == "$finish" or t.v == "$stop") then
		self:next()
		if self:accept("(") then
			if not self:is(")") then self:parseExpr() end
			self:expect(")")
		end
		self:expect(";")
		return { k = "finish", line = line }
	elseif self:accept(";") then
		return { k = "block", body = {}, line = line }
	end
	local lhs = self:parseLhs()
	local nb = false
	if self:accept("<=") then
		nb = true
	else
		self:expect("=")
	end
	local rhs = self:parseExpr()
	self:expect(";")
	return { k = nb and "nb" or "ba", lhs = lhs, rhs = rhs, line = line }
end

local BIN = {
	{ "||" },
	{ "&&" },
	{ "|" },
	{ "^", "~^", "^~" },
	{ "&" },
	{ "==", "!=", "===", "!==" },
	{ "<", ">", "<=", ">=" },
	{ "<<", ">>", "<<<", ">>>" },
	{ "+", "-" },
	{ "*", "/", "%" },
	{ "**" },
}
function P:parseExpr()
	local c = self:parseBin(1)
	if self:accept("?") then
		local line = c.line
		local a = self:parseExpr()
		self:expect(":")
		local b = self:parseExpr()
		return { k = "tern", c = c, a = a, b = b, line = line }
	end
	return c
end
function P:parseBin(level)
	if level > #BIN then return self:parseUnary() end
	local a = self:parseBin(level + 1)
	while true do
		local t = self:peek()
		if t.t ~= "op" then break end
		local hit = false
		for _, op in ipairs(BIN[level]) do
			if op == t.v then
				hit = true
				break
			end
		end
		if not hit then break end
		self.pos += 1
		a = { k = "bin", op = t.v, a = a, b = self:parseBin(level + 1), line = t.line }
	end
	return a
end
function P:parseUnary()
	local t = self:peek()
	if
		t.t == "op"
		and (t.v == "~" or t.v == "!" or t.v == "-" or t.v == "+" or t.v == "&" or t.v == "|" or t.v == "^" or t.v == "~&" or t.v == "~|" or t.v == "~^")
	then
		self.pos += 1
		return { k = "un", op = t.v, e = self:parseUnary(), line = t.line }
	end
	return self:parsePrimary()
end
function P:parsePrimary()
	local t = self:next()
	if t.t == "num" then return { k = "num", v = t.v, w = t.width, sized = t.sized, line = t.line } end
	if t.t == "op" and t.v == "(" then
		local e = self:parseExpr()
		self:expect(")")
		return e
	end
	if t.t == "op" and t.v == "{" then
		local first = self:parseExpr()
		if self:accept("{") then
			-- replication {n{x}}
			local parts = {}
			repeat
				table.insert(parts, self:parseExpr())
			until not self:accept(",")
			self:expect("}")
			self:expect("}")
			return { k = "rep", n = first, parts = parts, line = t.line }
		end
		local parts = { first }
		while self:accept(",") do
			table.insert(parts, self:parseExpr())
		end
		self:expect("}")
		return { k = "concat", parts = parts, line = t.line }
	end
	if t.t == "id" then
		if t.v == "$time" then return { k = "time", line = t.line } end
		if KEYWORDS[t.v] then fail(t.line, "Unexpected keyword '" .. t.v .. "'") end
		local node = { k = "id", name = t.v, line = t.line }
		if self:accept("[") then
			local a = self:parseExpr()
			if self:accept(":") then
				local b = self:parseExpr()
				self:expect("]")
				return { k = "part", name = t.v, msb = a, lsb = b, line = t.line }
			end
			self:expect("]")
			node = { k = "bit", name = t.v, idx = a, line = t.line }
			if self:accept("[") then
				local b = self:parseExpr()
				self:expect("]")
				return { k = "membit", name = t.v, idx = a, bit = b, line = t.line }
			end
		end
		return node
	end
	fail(t.line, "Unexpected " .. tostring(t.v or t.t))
end

-- Parse a source file into { modules = { name -> module }, order = { names } }
function VL.Parse(src: string)
	local ok, res = pcall(function()
		local p = setmetatable({ toks = tokenize(src), pos = 1 }, P)
		local mods, order = {}, {}
		while p:peek().t ~= "eof" do
			local m = p:parseModule()
			if mods[m.name] then fail(m.line, "Module " .. m.name .. " defined twice") end
			mods[m.name] = m
			table.insert(order, m.name)
		end
		if #order == 0 then fail(1, "No module found. A design starts with 'module name(...);'") end
		return { modules = mods, order = order }
	end)
	if ok then return res, nil end
	if typeof(res) == "table" then return nil, res end
	return nil, { line = 0, msg = "Internal HDL parser error: " .. tostring(res) }
end

----------------------------------------------------------------- elaboration (flattening)
-- Produces a flat design: signals, assigns, combinational/edge/process blocks, initials.
local Design = {}
Design.__index = Design

local function constEval(e, params, line)
	local k = e.k
	if k == "num" then return e.v end
	if k == "id" then
		local v = params[e.name]
		if v == nil then fail(e.line or line, "'" .. e.name .. "' is not a constant here") end
		return v
	end
	if k == "un" then
		local v = constEval(e.e, params, line)
		if e.op == "-" then return -v end
		if e.op == "~" then return bit32.bnot(v) end
		if e.op == "!" then return v == 0 and 1 or 0 end
		return v
	end
	if k == "bin" then
		local a, b = constEval(e.a, params, line), constEval(e.b, params, line)
		local op = e.op
		if op == "+" then
			return a + b
		elseif op == "-" then
			return a - b
		elseif op == "*" then
			return a * b
		elseif op == "/" then
			return b ~= 0 and a // b or 0
		elseif op == "%" then
			return b ~= 0 and a % b or 0
		elseif op == "**" then
			return a ^ b
		elseif op == "<<" then
			return bit32.lshift(a, b)
		elseif op == ">>" then
			return bit32.rshift(a, b)
		elseif op == "==" then
			return a == b and 1 or 0
		elseif op == "!=" then
			return a ~= b and 1 or 0
		elseif op == "<" then
			return a < b and 1 or 0
		elseif op == ">" then
			return a > b and 1 or 0
		end
	end
	if k == "tern" then return constEval(e.c, params, line) ~= 0 and constEval(e.a, params, line) or constEval(e.b, params, line) end
	fail(e.line or line, "Expression must be constant")
end

-- Rewrites identifiers in an AST with a hierarchical prefix and substitutes parameters.
local function rename(node, prefix, params, sigs)
	if typeof(node) ~= "table" then return node end
	local out = {}
	for k, v in pairs(node) do
		if typeof(v) == "table" then
			if #v > 0 then
				local arr = {}
				for i, x in ipairs(v) do
					arr[i] = rename(x, prefix, params, sigs)
				end
				out[k] = arr
			else
				out[k] = rename(v, prefix, params, sigs)
			end
		else
			out[k] = v
		end
	end
	if out.name and (out.k == "id" or out.k == "bit" or out.k == "part" or out.k == "membit") then
		if out.k == "id" and params[out.name] ~= nil and not sigs[out.name] then
			return { k = "num", v = params[out.name], w = 32, sized = false, line = out.line }
		end
		out.name = prefix .. out.name
	end
	if out.k == "sens" then out.name = prefix .. out.name end
	return out
end

function VL.Elaborate(parsed, topName: string?, maxInstances: number?)
	local ok, res = pcall(function()
		local top = topName or parsed.order[#parsed.order]
		if not parsed.modules[top] then fail(1, "Top module '" .. tostring(top) .. "' not found") end
		local d = setmetatable({
			signals = {},
			sigOrder = {},
			assigns = {},
			comb = {},
			edge = {},
			process = {},
			initials = {},
			top = top,
			ports = {},
			instCount = 0,
			warnings = {},
		}, Design)
		local budget = maxInstances or 64
		local function elab(modName, prefix, paramOverrides, depth, line)
			if depth > 8 then fail(line, "Module hierarchy too deep (recursive instantiation?)") end
			local m = parsed.modules[modName]
			if not m then fail(line, "Unknown module '" .. modName .. "'") end
			d.instCount += 1
			if d.instCount > budget then fail(line, "Too many module instances (max " .. budget .. ")") end
			local params = {}
			for i, pdef in ipairs(m.params) do
				local ov = paramOverrides and (paramOverrides[pdef.name] or (not pdef.localp and paramOverrides[i]))
				params[pdef.name] = ov ~= nil and ov or constEval(pdef.expr, params, pdef.line)
			end
			local sigs = {}
			for _, decl in ipairs(m.decls) do
				local w, lsb = 1, 0
				if decl.range then
					local msb = constEval(decl.range.msb, params, decl.line)
					lsb = constEval(decl.range.lsb, params, decl.line)
					if msb < lsb then
						msb, lsb = lsb, msb
					end
					w = msb - lsb + 1
				end
				if w > MAXW then fail(decl.line, "Signal '" .. decl.name .. "' is " .. w .. " bits wide; max is 32") end
				local full = prefix .. decl.name
				local existing = d.signals[full]
				local sig = existing or { name = full, w = w, lsb = lsb, value = 0, kind = decl.kind }
				if existing then
					-- "output reg q" declared again as "reg q"
					if decl.kind == "reg" then sig.kind = "reg" end
					if decl.range then
						sig.w, sig.lsb = w, lsb
					end
				end
				if decl.dir then sig.dir = decl.dir end
				if decl.memLo then
					local a, b = constEval(decl.memLo, params, decl.line), constEval(decl.memHi, params, decl.line)
					local lo, hi = math.min(a, b), math.max(a, b)
					if hi - lo + 1 > 4096 then fail(decl.line, "Memory too large (max 4096 words)") end
					sig.mem = table.create(hi - lo + 1, 0)
					sig.memLo, sig.memHi = lo, hi
				end
				if not existing then
					d.signals[full] = sig
					table.insert(d.sigOrder, full)
				end
				sigs[decl.name] = true
			end
			-- implicit 1-bit wires for undeclared port names in classic port lists
			for _, pn in ipairs(m.portOrder) do
				if not sigs[pn] then fail(m.line, "Port '" .. pn .. "' of module " .. modName .. " has no input/output declaration") end
			end
			for _, a in ipairs(m.assigns) do
				table.insert(d.assigns, { lhs = rename(a.lhs, prefix, params, sigs), rhs = rename(a.rhs, prefix, params, sigs), line = a.line })
			end
			for _, blk in ipairs(m.always) do
				local b = { kind = blk.kind, line = blk.line, body = rename(blk.body, prefix, params, sigs) }
				if blk.sens then
					b.sens = {}
					for _, s in ipairs(blk.sens) do
						if not sigs[s.name] then fail(blk.line, "Unknown signal '" .. s.name .. "' in sensitivity list") end
						table.insert(b.sens, { edge = s.edge, name = prefix .. s.name })
					end
				end
				if b.kind == "comb" then
					table.insert(d.comb, b)
				elseif b.kind == "edge" then
					table.insert(d.edge, b)
				else
					table.insert(d.process, b)
				end
			end
			for _, ini in ipairs(m.initials) do
				table.insert(d.initials, { body = rename(ini.body, prefix, params, sigs), line = ini.line })
			end
			for _, inst in ipairs(m.instances) do
				local child = parsed.modules[inst.module]
				if not child then fail(inst.line, "Unknown module '" .. inst.module .. "'") end
				local childPrefix = prefix .. inst.name .. "."
				local ov = {}
				for k, e in pairs(inst.params) do
					ov[k] = constEval(rename(e, prefix, params, sigs), {}, inst.line)
				end
				elab(inst.module, childPrefix, ov, depth + 1, inst.line)
				-- port connections become continuous assignments
				local conns = {}
				for i, e in ipairs(inst.positional) do
					local pn = child.portOrder[i]
					if not pn then fail(inst.line, "Too many port connections for " .. inst.module) end
					conns[pn] = e
				end
				for pn, e in pairs(inst.conns) do
					if not table.find(child.portOrder, pn) then fail(inst.line, inst.module .. " has no port '" .. pn .. "'") end
					conns[pn] = e
				end
				for pn, e in pairs(conns) do
					if e then
						local childSig = d.signals[childPrefix .. pn]
						local inner = { k = "id", name = childPrefix .. pn, line = inst.line }
						local outer = rename(e, prefix, params, sigs)
						if childSig.dir == "input" then
							table.insert(d.assigns, { lhs = inner, rhs = outer, line = inst.line })
						else
							if outer.k ~= "id" and outer.k ~= "bit" and outer.k ~= "part" and outer.k ~= "concat" then
								fail(inst.line, "Output port '" .. pn .. "' must connect to a signal")
							end
							table.insert(d.assigns, { lhs = outer, rhs = inner, line = inst.line })
						end
					end
				end
			end
			if depth == 0 then
				for _, pn in ipairs(m.portOrder) do
					local s = d.signals[prefix .. pn]
					table.insert(d.ports, { name = pn, dir = s.dir, w = s.w })
				end
			end
		end
		elab(top, "", nil, 0, 1)
		d:Check()
		return d
	end)
	if ok then return res, nil end
	if typeof(res) == "table" then return nil, res end
	return nil, { line = 0, msg = "Internal elaboration error: " .. tostring(res) }
end

----------------------------------------------------------------- static checks + synthesis estimate
local function walk(node, fn)
	if typeof(node) ~= "table" then return end
	fn(node)
	for _, v in pairs(node) do
		if typeof(v) == "table" then walk(v, fn) end
	end
end

local function lhsNames(lhs, out)
	if lhs.k == "concat" then
		for _, p in ipairs(lhs.parts) do
			lhsNames(p, out)
		end
	else
		out[lhs.name] = true
	end
end

function Design:Check()
	local function check(node, line)
		walk(node, function(n)
			if n.name and (n.k == "id" or n.k == "bit" or n.k == "part" or n.k == "membit") and not self.signals[n.name] then
				fail(n.line or line, "'" .. n.name .. "' is not declared")
			end
		end)
	end
	local drivenByAssign, drivenByEdge, drivenByComb = {}, {}, {}
	for _, a in ipairs(self.assigns) do
		check(a.lhs, a.line)
		check(a.rhs, a.line)
		lhsNames(a.lhs, drivenByAssign)
	end
	for _, list in ipairs({ self.comb, self.edge, self.process }) do
		for _, b in ipairs(list) do
			check(b.body, b.line)
			walk(b.body, function(n)
				if n.k == "nb" or n.k == "ba" then
					local names = {}
					lhsNames(n.lhs, names)
					for name in pairs(names) do
						local sig = self.signals[name]
						if sig.kind ~= "reg" then fail(n.line, "'" .. name .. "' is assigned in an always block, so it must be declared 'reg'") end
						if b.kind == "edge" then
							drivenByEdge[name] = true
						elseif b.kind == "comb" then
							drivenByComb[name] = true
						end
					end
				end
			end)
		end
	end
	for name in pairs(drivenByAssign) do
		local sig = self.signals[name]
		if sig.kind == "reg" and not sig.mem then fail(0, "'" .. name .. "' is a reg but is driven by 'assign'. Declare it as a wire") end
		if drivenByEdge[name] or drivenByComb[name] then fail(0, "'" .. name .. "' has multiple drivers (assign and always)") end
	end
	for _, p in ipairs(self.ports) do
		if p.dir == "output" and not (drivenByAssign[p.name] or drivenByEdge[p.name] or drivenByComb[p.name]) then
			table.insert(self.warnings, "Output '" .. p.name .. "' is never driven")
		end
	end
	self.drivenByEdge = drivenByEdge
end

-- Simulated "synthesis": resource and timing estimates from the elaborated RTL.
local OP_COST = {
	["+"] = 1,
	["-"] = 1,
	["*"] = 6,
	["/"] = 12,
	["%"] = 12,
	["<"] = 1,
	[">"] = 1,
	["<="] = 1,
	[">="] = 1,
	["=="] = 0.5,
	["!="] = 0.5,
	["&"] = 0.25,
	["|"] = 0.25,
	["^"] = 0.25,
	["<<"] = 1.5,
	[">>"] = 1.5,
}
function Design:Synthesize()
	local ff, luts, mux, memBits, depth = 0, 0, 0, 0, 0
	for name in pairs(self.drivenByEdge) do
		local s = self.signals[name]
		if s.mem then
			memBits += #s.mem * s.w
		else
			ff += s.w
		end
	end
	local function cost(node)
		local d = 0
		walk(node, function(n)
			if n.k == "bin" then
				luts += (OP_COST[n.op] or 0.5) * 4
				d += 1
			elseif n.k == "tern" or n.k == "if" or n.k == "case" then
				mux += 1
				luts += 2
				d += 1
			end
		end)
		depth = math.max(depth, d)
	end
	for _, a in ipairs(self.assigns) do
		cost(a.rhs)
	end
	for _, b in ipairs(self.comb) do
		cost(b.body)
	end
	for _, b in ipairs(self.edge) do
		cost(b.body)
	end
	luts = math.ceil(luts)
	local delayNs = 1.2 + 0.45 * math.min(depth, 40)
	return {
		flipFlops = ff,
		luts = luts,
		muxes = mux,
		memoryBits = memBits,
		logicDepth = depth,
		fmaxMHz = math.floor(1000 / delayNs),
		signals = #self.sigOrder,
		instances = self.instCount,
		utilisation = math.min(100, math.floor((luts / 1280) * 1000) / 10), -- Volta FPGA-1: 1280 LUTs
		note = "Estimated by CircuitVerse' simplified synthesis model. Not a real FPGA toolchain.",
	}
end

-- RTL netlist summary: what drives each signal (used by the "Generated circuit" view).
function Design:Netlist()
	local out = {}
	local function deps(node)
		local set, list = {}, {}
		walk(node, function(n)
			if n.name and (n.k == "id" or n.k == "bit" or n.k == "part" or n.k == "membit") and not set[n.name] then
				set[n.name] = true
				table.insert(list, n.name)
			end
		end)
		return list
	end
	for _, a in ipairs(self.assigns) do
		local names = {}
		lhsNames(a.lhs, names)
		for n in pairs(names) do
			table.insert(out, { signal = n, kind = "comb", from = deps(a.rhs) })
		end
	end
	for _, b in ipairs(self.edge) do
		local targets = {}
		walk(b.body, function(n)
			if n.k == "nb" or n.k == "ba" then lhsNames(n.lhs, targets) end
		end)
		local clk = b.sens and b.sens[1] and b.sens[1].name or "?"
		for n in pairs(targets) do
			table.insert(out, { signal = n, kind = "register", clock = clk, from = deps(b.body) })
		end
	end
	for _, b in ipairs(self.comb) do
		local targets = {}
		walk(b.body, function(n)
			if n.k == "nb" or n.k == "ba" then lhsNames(n.lhs, targets) end
		end)
		for n in pairs(targets) do
			table.insert(out, { signal = n, kind = "comb", from = deps(b.body) })
		end
	end
	return out
end

----------------------------------------------------------------- simulator
local Sim = {}
Sim.__index = Sim

function VL.NewSim(design)
	local self = setmetatable({
		d = design,
		time = 0,
		nb = {},
		display = {},
		finished = false,
		procs = {},
		evals = 0,
		maxEvalsPerStep = 200000,
		wave = {},
		waveSignals = {},
		waveLimit = 512,
	}, Sim)
	for _, name in ipairs(design.sigOrder) do
		local s = design.signals[name]
		s.value = 0
		s.prev = 0
		if s.mem then
			for i = 1, #s.mem do
				s.mem[i] = 0
			end
		end
	end
	-- initial blocks and `always #N` become cooperative processes
	for _, ini in ipairs(design.initials) do
		table.insert(self.procs, { body = ini.body, co = nil, wake = 0, loop = false })
	end
	for _, b in ipairs(design.process) do
		table.insert(self.procs, { body = b.body, co = nil, wake = 0, loop = true })
	end
	return self
end

local function rd(sim, name)
	return sim.d.signals[name]
end

-- Evaluate expression; returns value, width. ctx = context width for arithmetic.
function Sim:Eval(e, ctx: number?)
	self.evals += 1
	if self.evals > self.maxEvalsPerStep then
		error({ line = e.line or 0, msg = "Simulation step limit reached (combinational loop or very large design?)", runtime = true }, 0)
	end
	local k = e.k
	if k == "num" then return e.v, e.sized and e.w or math.max(ctx or 0, 32) end
	if k == "id" then
		local s = rd(self, e.name)
		if s.mem then error({ line = e.line, msg = "Memory '" .. e.name .. "' must be indexed", runtime = true }, 0) end
		return s.value, s.w
	end
	if k == "bit" then
		local s = rd(self, e.name)
		local idx = self:Eval(e.idx)
		if s.mem then
			local i = idx - s.memLo + 1
			return s.mem[i] or 0, s.w
		end
		local b = idx - s.lsb
		if b < 0 or b >= s.w then return 0, 1 end
		return bit32.extract(s.value, b, 1), 1
	end
	if k == "membit" then
		local s = rd(self, e.name)
		local word = s.mem and (s.mem[self:Eval(e.idx) - s.memLo + 1] or 0) or 0
		local b = self:Eval(e.bit)
		if b < 0 or b >= s.w then return 0, 1 end
		return bit32.extract(word, b, 1), 1
	end
	if k == "part" then
		local s = rd(self, e.name)
		local msb, lsb = self:Eval(e.msb), self:Eval(e.lsb)
		if msb < lsb then
			msb, lsb = lsb, msb
		end
		local w = msb - lsb + 1
		local off = lsb - s.lsb
		if off < 0 or off + w > s.w then
			error({ line = e.line, msg = "Part select [" .. msb .. ":" .. lsb .. "] is outside '" .. e.name .. "'", runtime = true }, 0)
		end
		return bit32.extract(s.value, off, w), w
	end
	if k == "concat" then
		local v, w = 0, 0
		for _, p in ipairs(e.parts) do
			local pv, pw = self:Eval(p)
			if not p.sized and p.k == "num" then pw = 32 end
			v = trunc(v * 2 ^ pw + trunc(pv, pw), MAXW)
			w += pw
		end
		return v, math.min(w, MAXW)
	end
	if k == "rep" then
		local n = self:Eval(e.n)
		local v, w = 0, 0
		for _ = 1, math.clamp(n, 0, 32) do
			for _, p in ipairs(e.parts) do
				local pv, pw = self:Eval(p)
				v = trunc(v * 2 ^ pw + trunc(pv, pw), MAXW)
				w += pw
			end
		end
		return v, math.min(w, MAXW)
	end
	if k == "time" then return self.time, 32 end
	if k == "tern" then
		local c = self:Eval(e.c)
		local a, wa = self:Eval(e.a, ctx)
		local b, wb = self:Eval(e.b, ctx)
		local w = math.max(wa, wb)
		return c ~= 0 and a or b, w
	end
	if k == "un" then
		local op = e.op
		if op == "!" then
			local v = self:Eval(e.e)
			return v == 0 and 1 or 0, 1
		end
		local v, w = self:Eval(e.e, ctx)
		if op == "~" then
			w = math.max(w, ctx or 0)
			return trunc(bit32.bnot(v), w), w
		elseif op == "-" then
			w = math.max(w, ctx or 0)
			return trunc(-v, w), w
		elseif op == "+" then
			return v, w
		end
		-- reductions
		local m = mask(w)
		v = bit32.band(v, m)
		local r
		if op == "&" or op == "~&" then
			r = (v == m) and 1 or 0
		elseif op == "|" or op == "~|" then
			r = (v ~= 0) and 1 or 0
		else
			local c = 0
			local x = v
			while x ~= 0 do
				c += bit32.band(x, 1)
				x = bit32.rshift(x, 1)
			end
			r = c % 2
		end
		if op == "~&" or op == "~|" or op == "~^" then r = 1 - r end
		return r, 1
	end
	if k == "bin" then
		local op = e.op
		if op == "&&" or op == "||" then
			local a = self:Eval(e.a)
			if op == "&&" then
				if a == 0 then return 0, 1 end
				return (self:Eval(e.b) ~= 0) and 1 or 0, 1
			end
			if a ~= 0 then return 1, 1 end
			return (self:Eval(e.b) ~= 0) and 1 or 0, 1
		end
		local isCmp = op == "==" or op == "!=" or op == "===" or op == "!==" or op == "<" or op == ">" or op == "<=" or op == ">="
		local isShift = op == "<<" or op == ">>" or op == "<<<" or op == ">>>"
		local a, wa = self:Eval(e.a, (not isCmp) and ctx or nil)
		local b, wb = self:Eval(e.b, (not isCmp and not isShift) and ctx or nil)
		local w = isShift and math.max(wa, ctx or 0) or math.max(wa, wb, isCmp and 0 or (ctx or 0))
		w = math.min(w, MAXW)
		a, b = trunc(a, w), isShift and b or trunc(b, w)
		if op == "+" then return trunc(a + b, w), w end
		if op == "-" then return trunc(a - b, w), w end
		if op == "*" then return trunc(a * b, w), w end
		if op == "/" then return b == 0 and 0 or trunc(a // b, w), w end
		if op == "%" then return b == 0 and 0 or trunc(a % b, w), w end
		if op == "**" then return trunc(a ^ b, w), w end
		if op == "&" then return bit32.band(a, b), w end
		if op == "|" then return bit32.bor(a, b), w end
		if op == "^" then return bit32.bxor(a, b), w end
		if op == "~^" or op == "^~" then return trunc(bit32.bnot(bit32.bxor(a, b)), w), w end
		if op == "<<" or op == "<<<" then return b >= 32 and 0 or trunc(bit32.lshift(a, b), w), w end
		if op == ">>" or op == ">>>" then return b >= 32 and 0 or bit32.rshift(a, b), w end
		if op == "==" or op == "===" then return a == b and 1 or 0, 1 end
		if op == "!=" or op == "!==" then return a ~= b and 1 or 0, 1 end
		if op == "<" then return a < b and 1 or 0, 1 end
		if op == ">" then return a > b and 1 or 0, 1 end
		if op == "<=" then return a <= b and 1 or 0, 1 end
		if op == ">=" then return a >= b and 1 or 0, 1 end
	end
	error({ line = e.line or 0, msg = "Unsupported expression", runtime = true }, 0)
end

local function lhsWidth(sim, lhs): number
	local s = lhs.name and rd(sim, lhs.name)
	if lhs.k == "id" then return s.w end
	if lhs.k == "bit" then return s.mem and s.w or 1 end
	if lhs.k == "membit" then return 1 end
	if lhs.k == "part" then
		local m, l = sim:Eval(lhs.msb), sim:Eval(lhs.lsb)
		return math.abs(m - l) + 1
	end
	local w = 0
	for _, p in ipairs(lhs.parts) do
		w += lhsWidth(sim, p)
	end
	return w
end

-- Compute the list of {sig, kind, ...} writes for an assignment to lhs; returns true if any value changed.
function Sim:Write(lhs, value: number, writes)
	if lhs.k == "concat" then
		local shift = 0
		for i = #lhs.parts, 1, -1 do
			local p = lhs.parts[i]
			local pw = lhsWidth(self, p)
			self:Write(p, bit32.extract(trunc(value, MAXW), math.min(shift, 31), math.max(1, math.min(pw, 32 - math.min(shift, 31)))), writes)
			shift += pw
		end
		return
	end
	local s = rd(self, lhs.name)
	if lhs.k == "id" then
		table.insert(writes, { s = s, v = trunc(value, s.w) })
	elseif lhs.k == "bit" then
		local idx = self:Eval(lhs.idx)
		if s.mem then
			local i = idx - s.memLo + 1
			if i >= 1 and i <= #s.mem then table.insert(writes, { s = s, mem = i, v = trunc(value, s.w) }) end
		else
			local b = idx - s.lsb
			if b >= 0 and b < s.w then table.insert(writes, { s = s, bit = b, bw = 1, v = bit32.band(value, 1) }) end
		end
	elseif lhs.k == "part" then
		local m, l = self:Eval(lhs.msb), self:Eval(lhs.lsb)
		if m < l then
			m, l = l, m
		end
		local off, w = l - s.lsb, m - l + 1
		if off >= 0 and off + w <= s.w then table.insert(writes, { s = s, bit = off, bw = w, v = trunc(value, w) }) end
	elseif lhs.k == "membit" then
		local i = self:Eval(lhs.idx) - s.memLo + 1
		local b = self:Eval(lhs.bit)
		if s.mem and i >= 1 and i <= #s.mem and b >= 0 and b < s.w then table.insert(writes, { s = s, mem = i, bit = b, bw = 1, v = bit32.band(value, 1) }) end
	end
end

local function applyWrite(wr): boolean
	local s = wr.s
	if wr.mem then
		local old = s.mem[wr.mem]
		local new = wr.bit and bit32.replace(old, wr.v, wr.bit, wr.bw) or wr.v
		s.mem[wr.mem] = new
		if old ~= new then s.memVersion = (s.memVersion or 0) + 1 end
		return old ~= new
	end
	local old = s.value
	local new = wr.bit and bit32.replace(old, wr.v, wr.bit, wr.bw) or wr.v
	s.value = new
	return old ~= new
end

-- Execute a procedural statement. nbQueue collects non-blocking writes.
function Sim:Exec(st, nbQueue)
	local k = st.k
	if k == "block" then
		for _, s in ipairs(st.body) do
			if self:Exec(s, nbQueue) == "finish" then return "finish" end
		end
	elseif k == "ba" or k == "nb" then
		local v = self:Eval(st.rhs, lhsWidth(self, st.lhs))
		local writes = {}
		self:Write(st.lhs, v, writes)
		if k == "ba" then
			for _, w in ipairs(writes) do
				applyWrite(w)
			end
		else
			for _, w in ipairs(writes) do
				table.insert(nbQueue, w)
			end
		end
	elseif k == "if" then
		if self:Eval(st.c) ~= 0 then
			return self:Exec(st.a, nbQueue)
		elseif st.b then
			return self:Exec(st.b, nbQueue)
		end
	elseif k == "case" then
		local v, w = self:Eval(st.e)
		for _, item in ipairs(st.items) do
			for _, ve in ipairs(item.vals) do
				local cv = self:Eval(ve, w)
				if trunc(cv, w) == trunc(v, w) then return self:Exec(item.stmt, nbQueue) end
			end
		end
		if st.default then return self:Exec(st.default, nbQueue) end
	elseif k == "for" then
		local writes = {}
		self:Write(st.init.lhs, self:Eval(st.init.rhs), writes)
		for _, w in ipairs(writes) do
			applyWrite(w)
		end
		local guard = 0
		while self:Eval(st.cond) ~= 0 do
			guard += 1
			if guard > 4096 then error({ line = st.line, msg = "for loop ran more than 4096 iterations", runtime = true }, 0) end
			if self:Exec(st.body, nbQueue) == "finish" then return "finish" end
			local w2 = {}
			self:Write(st.step.lhs, self:Eval(st.step.rhs), w2)
			for _, w in ipairs(w2) do
				applyWrite(w)
			end
		end
	elseif k == "delay" then
		local amt = self:Eval(st.amount)
		if not coroutine.isyieldable() then
			error({ line = st.line, msg = "#delays are only allowed in initial blocks and 'always #N' (testbenches)", runtime = true }, 0)
		end
		coroutine.yield(amt)
		if st.stmt then return self:Exec(st.stmt, nbQueue) end
	elseif k == "display" then
		self:Display(st)
	elseif k == "finish" then
		self.finished = true
		return "finish"
	end
	return nil
end

function Sim:Display(st)
	local parts = {}
	local args = st.args
	local fmt = args[1] and args[1].k == "str" and args[1].v or nil
	local ai = fmt and 2 or 1
	if fmt then
		local s = string.gsub(fmt, "%%(%d*)([dbhxtsc%%])", function(_width, c)
			if c == "%" then return "%" end
			if c == "t" then return tostring(self.time) end
			local e = args[ai]
			ai += 1
			if not e then return "?" end
			local v, w = self:Eval(e)
			if c == "d" then return tostring(v) end
			if c == "h" or c == "x" then return string.format("%x", v) end
			if c == "c" then return string.char(bit32.band(v, 255)) end
			if c == "b" then
				local bits = {}
				for i = w - 1, 0, -1 do
					table.insert(bits, tostring(bit32.extract(v, i, 1)))
				end
				return table.concat(bits)
			end
			return tostring(v)
		end)
		table.insert(parts, s)
	end
	for i = ai, #args do
		local e = args[i]
		if e.k == "str" then
			table.insert(parts, e.v)
		else
			table.insert(parts, tostring((self:Eval(e))))
		end
	end
	table.insert(self.display, string.format("[t=%d] ", self.time) .. table.concat(parts, " "))
	if #self.display > 200 then table.remove(self.display, 1) end
end

-- Settle all combinational logic (assigns + always @*), then fire edge-triggered blocks.
function Sim:Settle()
	local d = self.d
	for _ = 1, 16 do
		-- combinational fixed point
		local stable = false
		for _ = 1, 64 do
			local changed = false
			for _, a in ipairs(d.assigns) do
				local v = self:Eval(a.rhs, lhsWidth(self, a.lhs))
				local writes = {}
				self:Write(a.lhs, v, writes)
				for _, w in ipairs(writes) do
					if applyWrite(w) then changed = true end
				end
			end
			for _, b in ipairs(d.comb) do
				local snapshot = {}
				for _, name in ipairs(d.sigOrder) do
					snapshot[name] = d.signals[name].value
				end
				local q = {}
				self:Exec(b.body, q)
				for _, w in ipairs(q) do
					applyWrite(w)
				end
				for _, name in ipairs(d.sigOrder) do
					if d.signals[name].value ~= snapshot[name] then
						changed = true
						break
					end
				end
			end
			if not changed then
				stable = true
				break
			end
		end
		if not stable then error({ line = 0, msg = "Combinational loop: signals never settle (feedback without a register?)", runtime = true }, 0) end
		-- edge detection
		local fired = {}
		for _, b in ipairs(d.edge) do
			for _, s in ipairs(b.sens) do
				local sig = d.signals[s.name]
				local prev, cur = bit32.band(sig.prev, 1), bit32.band(sig.value, 1)
				if (s.edge == "pos" and prev == 0 and cur == 1) or (s.edge == "neg" and prev == 1 and cur == 0) then
					table.insert(fired, b)
					break
				end
			end
		end
		for _, name in ipairs(d.sigOrder) do
			local s = d.signals[name]
			s.prev = s.value
		end
		if #fired == 0 then return end
		local nbq = {}
		for _, b in ipairs(fired) do
			self:Exec(b.body, nbq)
		end
		for _, w in ipairs(nbq) do
			applyWrite(w)
		end
	end
	error({ line = 0, msg = "Too many cascaded clock edges in one step", runtime = true }, 0)
end

function Sim:Set(name: string, value: number)
	local s = self.d.signals[name]
	if not s then return false end
	s.value = trunc(value, s.w)
	return true
end

function Sim:Get(name: string): number
	local s = self.d.signals[name]
	return s and s.value or 0
end

-- Advance simulation time by `units`, running testbench processes. Returns ok, err.
function Sim:Advance(units: number)
	local ok, err = pcall(function()
		self.evals = 0
		local target = self.time + units
		local guard = 0
		while true do
			guard += 1
			if guard > 4096 then break end
			-- next process wake-up
			local nextT = target
			for _, p in ipairs(self.procs) do
				if not p.done and p.wake < nextT then nextT = p.wake end
			end
			self.time = math.max(self.time, nextT)
			for _, p in ipairs(self.procs) do
				if not p.done and p.wake <= self.time then
					if not p.co then
						p.co = coroutine.create(function()
							repeat
								local q = {}
								local r = self:Exec(p.body, q)
								for _, w in ipairs(q) do
									applyWrite(w)
								end
								if r == "finish" then return end
								if p.loop and not p.hadDelay then coroutine.yield(1) end
							until not p.loop
						end)
					end
					local okr, amt = coroutine.resume(p.co)
					if not okr then error(amt, 0) end
					if coroutine.status(p.co) == "dead" then
						p.done = true
					else
						p.hadDelay = true
						p.wake = self.time + math.max(1, tonumber(amt) or 1)
					end
				end
			end
			self:Settle()
			self:Record()
			if self.time >= target or self.finished then break end
		end
	end)
	if not ok then
		self.error = err
		return false, err
	end
	return true, nil
end

-- One full clock cycle for designs driven by the board clock (no testbench).
function Sim:Clock(clkName: string, cycles: number?)
	local ok, err = pcall(function()
		for _ = 1, cycles or 1 do
			self.evals = 0
			self:Set(clkName, 1)
			self:Settle()
			self.time += 1
			self:Record()
			self:Set(clkName, 0)
			self:Settle()
			self.time += 1
			self:Record()
		end
	end)
	if not ok then
		self.error = err
		return false, err
	end
	return true, nil
end

function Sim:Watch(names: { string })
	self.waveSignals = names
	self.wave = {}
end

function Sim:Record()
	if #self.waveSignals == 0 then return end
	local row = { t = self.time }
	for i, n in ipairs(self.waveSignals) do
		row[i] = self:Get(n)
	end
	table.insert(self.wave, row)
	if #self.wave > self.waveLimit then table.remove(self.wave, 1) end
end

-- Convenience: parse + elaborate + simulator. Returns sim, design, errors(list of {line,msg}).
function VL.Compile(src: string, top: string?)
	local parsed, perr = VL.Parse(src)
	if not parsed then return nil, nil, { perr } end
	local design, eerr = VL.Elaborate(parsed, top)
	if not design then return nil, nil, { eerr } end
	return VL.NewSim(design), design, nil
end

VL.Sim = Sim
VL.Design = Design
return VL
