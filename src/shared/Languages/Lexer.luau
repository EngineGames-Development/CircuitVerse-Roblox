--!strict
-- CircuitVerse Lexer: tokenizer shared by CLite (C/Arduino-style) and PyLite (Python-style).
-- Produces { t = kind, v = value, line = n, float = bool? } tokens. Kinds:
--   num, str, id, op, nl (PyLite only), indent, dedent, eof
-- Errors are raised as { line = n, msg = string } tables so callers can show them in the IDE.

local Lexer = {}

export type Token = { t: string, v: any, line: number, float: boolean? }

local C_OPS = {
	"<<=", ">>=", "...",
	"==", "!=", "<=", ">=", "&&", "||", "++", "--", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<", ">>", "->", "::",
	"+", "-", "*", "/", "%", "=", "<", ">", "!", "~", "&", "|", "^", "?", ":", ";", ",", ".", "(", ")", "[", "]", "{", "}",
}
local PY_OPS = {
	"**=", "//=",
	"==", "!=", "<=", ">=", "+=", "-=", "*=", "/=", "%=", "**", "//", "<<", ">>", "->",
	"+", "-", "*", "/", "%", "=", "<", ">", "~", "&", "|", "^", ":", ",", ".", "(", ")", "[", "]", "{", "}",
}

local function fail(line: number, msg: string): never
	error({ line = line, msg = msg }, 0)
end

local function readString(src: string, i: number, quote: string, line: number): (string, number)
	local buf = {}
	local j = i + 1
	while true do
		local ch = string.sub(src, j, j)
		if ch == "" or ch == "\n" then
			fail(line, "Unterminated string")
		end
		if ch == quote then
			break
		end
		if ch == "\\" then
			local nx = string.sub(src, j + 1, j + 1)
			local map = { n = "\n", t = "\t", r = "\r", ["0"] = "\0", ["\\"] = "\\", ["'"] = "'", ['"'] = '"' }
			table.insert(buf, map[nx] or nx)
			j += 2
		else
			table.insert(buf, ch)
			j += 1
		end
		if #buf > 1024 then
			fail(line, "String literal too long (max 1024 characters)")
		end
	end
	return table.concat(buf), j + 1
end

local function readNumber(src: string, i: number, line: number): (number, number, boolean)
	local hex = string.match(src, "^0[xX]([%x]+)", i)
	if hex then
		local j = i + 2 + #hex
		local suffix = string.match(src, "^[uUlL]+", j)
		return tonumber(hex, 16) :: number, j + (suffix and #suffix or 0), false
	end
	local bin = string.match(src, "^0[bB]([01]+)", i)
	if bin then
		return tonumber(bin, 2) :: number, i + 2 + #bin, false
	end
	local num = string.match(src, "^%d*%.?%d+[eE][%+%-]?%d+", i)
		or string.match(src, "^%d+%.%d*", i)
		or string.match(src, "^%.%d+", i)
		or string.match(src, "^%d+", i)
	if not num then
		fail(line, "Bad number")
	end
	local isFloat = string.find(num, "[%.eE]") ~= nil
	local j = i + #num
	local suffix = string.match(src, "^[uUlLfF]+", j)
	if suffix then
		if string.find(suffix, "[fF]") then
			isFloat = true
		end
		j += #suffix
	end
	return tonumber(num) :: number, j, isFloat
end

-- mode: "c" or "py"
function Lexer.Tokenize(src: string, mode: string): { Token }
	if #src > 20000 then
		fail(1, "Program too long")
	end
	local ops = mode == "py" and PY_OPS or C_OPS
	local toks: { Token } = {}
	local i, line = 1, 1
	local n = #src
	local indents = { 0 }
	local atLineStart = true
	local depth = 0 -- bracket nesting (PyLite ignores newlines inside brackets)
	local function push(t: string, v: any, f: boolean?)
		table.insert(toks, { t = t, v = v, line = line, float = f })
		if #toks > 8000 then
			fail(line, "Program has too many tokens")
		end
	end
	while i <= n do
		if mode == "py" and atLineStart and depth == 0 then
			-- measure indentation
			local ws = string.match(src, "^[ \t]*", i) :: string
			local after = string.sub(src, i + #ws, i + #ws)
			if after == "\n" or after == "#" or after == "" or after == "\r" then
				-- blank or comment-only line: skip without touching indentation
				i += #ws
			else
				local width = 0
				for k = 1, #ws do
					width += (string.sub(ws, k, k) == "\t") and 4 or 1
				end
				if width > indents[#indents] then
					table.insert(indents, width)
					push("indent", width)
				else
					while width < indents[#indents] do
						table.remove(indents)
						push("dedent", width)
					end
					if width ~= indents[#indents] then
						fail(line, "Indentation does not match any outer block")
					end
				end
				i += #ws
				atLineStart = false
			end
		end
		local ch = string.sub(src, i, i)
		if ch == "\n" then
			if mode == "py" and depth == 0 then
				if #toks > 0 and toks[#toks].t ~= "nl" and toks[#toks].t ~= "indent" and toks[#toks].t ~= "dedent" then
					push("nl", nil)
				end
				atLineStart = true
			end
			line += 1
			i += 1
		elseif ch == " " or ch == "\t" or ch == "\r" then
			i += 1
		elseif mode == "c" and string.sub(src, i, i + 1) == "//" then
			local e = string.find(src, "\n", i, true)
			i = e or n + 1
		elseif mode == "c" and string.sub(src, i, i + 1) == "/*" then
			local e = string.find(src, "*/", i + 2, true)
			if not e then
				fail(line, "Unterminated /* comment")
			end
			for _ in string.gmatch(string.sub(src, i, e), "\n") do
				line += 1
			end
			i = (e :: number) + 2
		elseif mode == "py" and ch == "#" then
			local e = string.find(src, "\n", i, true)
			i = e or n + 1
		elseif mode == "c" and ch == "#" then
			-- preprocessor: #define NAME value  (others such as #include are ignored)
			local e = string.find(src, "\n", i, true) or n + 1
			local directive = string.sub(src, i, e - 1)
			local name, value = string.match(directive, "^#%s*define%s+([%a_][%w_]*)%s+(.-)%s*$")
			if name then
				push("define", { name = name, value = value })
			end
			i = e
		elseif string.match(ch, "%d") or (ch == "." and string.match(string.sub(src, i + 1, i + 1), "%d")) then
			local v, j, f = readNumber(src, i, line)
			push("num", v, f)
			i = j
		elseif string.match(ch, "[%a_]") then
			local id = string.match(src, "^[%a_][%w_]*", i) :: string
			if mode == "py" and (id == "f" or id == "F") and (string.sub(src, i + 1, i + 1) == '"' or string.sub(src, i + 1, i + 1) == "'") then
				local s, j = readString(src, i + 1, string.sub(src, i + 1, i + 1), line)
				push("fstr", s)
				i = j
			else
				push("id", id)
				i += #id
			end
		elseif ch == '"' or ch == "'" then
			local s, j = readString(src, i, ch, line)
			if mode == "c" and ch == "'" then
				if #s ~= 1 then
					fail(line, "Character literal must be one character")
				end
				push("num", string.byte(s), false)
			else
				push("str", s)
			end
			i = j
		else
			local matched = nil
			for _, op in ipairs(ops) do
				if string.sub(src, i, i + #op - 1) == op then
					matched = op
					break
				end
			end
			if not matched then
				fail(line, "Unexpected character '" .. ch .. "'")
			end
			local m = matched :: string
			if m == "(" or m == "[" or m == "{" then
				depth += 1
			elseif m == ")" or m == "]" or m == "}" then
				depth = math.max(0, depth - 1)
			end
			push("op", m)
			i += #m
		end
	end
	if mode == "py" then
		if #toks > 0 and toks[#toks].t ~= "nl" then
			push("nl", nil)
		end
		while #indents > 1 do
			table.remove(indents)
			push("dedent", 0)
		end
	end
	push("eof", nil)
	return toks
end

return Lexer
