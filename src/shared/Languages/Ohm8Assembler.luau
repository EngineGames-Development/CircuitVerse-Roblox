-- CircuitVerse OHM-8 assembler. Two-pass, labels, comments, .byte/.org directives.
--   NOP              00 00        LDA addr  01 aa     LDI #imm  02 ii     STA addr  03 aa
--   ADD addr         04 aa        SUB addr  05 aa     ADI #imm  06 ii     AND addr  07 aa
--   OR  addr         08 aa        XOR addr  09 aa     JMP addr  0A aa     JZ  addr  0B aa
--   JC  addr         0C aa        OUT       0D 00     IN        0E 00     HLT       0F 00
-- Operands: decimal, 0x hex, 0b binary, 'c' characters or labels.
local Asm = {}

Asm.Opcodes = {
	NOP = 0x0,
	LDA = 0x1,
	LDI = 0x2,
	STA = 0x3,
	ADD = 0x4,
	SUB = 0x5,
	ADI = 0x6,
	AND = 0x7,
	OR = 0x8,
	XOR = 0x9,
	JMP = 0xA,
	JZ = 0xB,
	JC = 0xC,
	OUT = 0xD,
	IN = 0xE,
	HLT = 0xF,
}
local NO_OPERAND = { NOP = true, OUT = true, IN = true, HLT = true }

local function parseNum(s: string): number?
	if string.match(s, "^0[xX]%x+$") then return tonumber(string.sub(s, 3), 16) end
	if string.match(s, "^0[bB][01]+$") then return tonumber(string.sub(s, 3), 2) end
	if string.match(s, "^'.'$") then return string.byte(s, 2) end
	if string.match(s, "^%-?%d+$") then return tonumber(s) end
	return nil
end

-- Returns bytes (array of 256 numbers), listing (array of {addr, text}), or nil, errors
function Asm.Assemble(src: string)
	if #src > 8000 then return nil, { { line = 1, msg = "Program too long" } } end
	local lines = {}
	for l in string.gmatch(src .. "\n", "(.-)\r?\n") do
		table.insert(lines, l)
	end
	local labels, errors = {}, {}
	local function pass(emit: boolean)
		local addr = 0
		local mem = table.create(256, 0)
		local listing = {}
		for ln, raw in ipairs(lines) do
			local text = string.gsub(raw, ";.*$", "")
			text = string.gsub(text, "^%s+", "")
			text = string.gsub(text, "%s+$", "")
			local label, rest = string.match(text, "^([%a_][%w_]*):%s*(.*)$")
			if label then
				if not emit then
					if labels[string.upper(label)] then table.insert(errors, { line = ln, msg = "Label " .. label .. " defined twice" }) end
					labels[string.upper(label)] = addr
				end
				text = rest
			end
			if text ~= "" then
				local mnem, arg = string.match(text, "^([%.%a]+)%s*(.-)$")
				if not mnem then
					if emit then table.insert(errors, { line = ln, msg = "Cannot parse: " .. text }) end
				else
					mnem = string.upper(mnem)
					local function value(s: string): number?
						s = string.gsub(s, "^#", "")
						local n = parseNum(s)
						if n then return n % 256 end
						local lv = labels[string.upper(s)]
						if lv == nil and emit then table.insert(errors, { line = ln, msg = "Unknown label or value '" .. s .. "'" }) end
						return lv or 0
					end
					if mnem == ".ORG" then
						addr = value(arg) or addr
					elseif mnem == ".BYTE" then
						for item in string.gmatch(arg, "[^,%s]+") do
							if addr > 255 then
								table.insert(errors, { line = ln, msg = "Program exceeds 256 bytes" })
								break
							end
							mem[addr + 1] = value(item) or 0
							addr += 1
						end
					else
						local op = Asm.Opcodes[mnem]
						if not op then
							if emit then table.insert(errors, { line = ln, msg = "Unknown instruction '" .. mnem .. "'" }) end
						else
							if addr > 254 then
								table.insert(errors, { line = ln, msg = "Program exceeds 256 bytes" })
								break
							end
							local operand = 0
							if NO_OPERAND[mnem] then
								if arg ~= "" and emit then table.insert(errors, { line = ln, msg = mnem .. " takes no operand" }) end
							else
								if arg == "" then
									if emit then table.insert(errors, { line = ln, msg = mnem .. " needs an operand" }) end
								else
									operand = value(arg) or 0
								end
							end
							mem[addr + 1] = op
							mem[addr + 2] = operand
							table.insert(listing, { addr = addr, line = ln, text = string.format("%02X: %02X %02X   %s", addr, op, operand, text) })
							addr += 2
						end
					end
				end
			end
		end
		return mem, listing
	end
	pass(false)
	local mem, listing = pass(true)
	if #errors > 0 then return nil, errors end
	return mem, listing
end

return Asm
