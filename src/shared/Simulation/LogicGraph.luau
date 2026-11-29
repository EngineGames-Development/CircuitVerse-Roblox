-- CircuitVerse LogicGraph: the data model behind the node-based digital logic editor and the CPU
-- builder. A graph compiles to VeriLite source, so gate circuits, HDL designs and the CPU all run
-- on the same simulator (Languages/VeriLite). Players can also export their graph as HDL text.
local VL = require(script.Parent.Parent.Languages.VeriLite)
local Lib = require(script.Parent.Parent.Languages.HdlLibrary)

local Graph = {}

-- Node types: inputs/outputs list port names and widths. `hdl` produces the VeriLite body.
local T = {}
Graph.Types = T

local function gate2(op, invert)
	return {
		ins = { { "a", 1 }, { "b", 1 } },
		outs = { { "y", 1 } },
		category = "Gates",
		hdl = function(_n, i, o)
			local e = "(" .. i.a .. " " .. op .. " " .. i.b .. ")"
			if invert then e = "~" .. e end
			return "assign " .. o.y .. " = " .. e .. ";"
		end,
	}
end
T.AND = gate2("&")
T.OR = gate2("|")
T.XOR = gate2("^")
T.NAND = gate2("&", true)
T.NOR = gate2("|", true)
T.XNOR = gate2("^", true)
T.NOT = {
	ins = { { "a", 1 } },
	outs = { { "y", 1 } },
	category = "Gates",
	hdl = function(_n, i, o)
		return "assign " .. o.y .. " = ~" .. i.a .. ";"
	end,
}
T.BUF = {
	ins = { { "a", 1 } },
	outs = { { "y", 1 } },
	category = "Gates",
	hdl = function(_n, i, o)
		return "assign " .. o.y .. " = " .. i.a .. ";"
	end,
}
T.INPUT = { ins = {}, outs = { { "y", 1 } }, category = "I/O", io = "in" }
T.OUTPUT = { ins = { { "a", 1 } }, outs = {}, category = "I/O", io = "out" }
T.CLOCK = { ins = {}, outs = { { "y", 1 } }, category = "I/O", io = "clock" }
T.CONST1 = {
	ins = {},
	outs = { { "y", 1 } },
	category = "I/O",
	hdl = function(_n, _i, o)
		return "assign " .. o.y .. " = 1'b1;"
	end,
}
T.MUX2 = {
	ins = { { "a", 1 }, { "b", 1 }, { "sel", 1 } },
	outs = { { "y", 1 } },
	category = "Blocks",
	hdl = function(_n, i, o)
		return "assign " .. o.y .. " = " .. i.sel .. " ? " .. i.b .. " : " .. i.a .. ";"
	end,
}
T.DEMUX2 = {
	ins = { { "a", 1 }, { "sel", 1 } },
	outs = { { "y0", 1 }, { "y1", 1 } },
	category = "Blocks",
	hdl = function(_n, i, o)
		return "assign " .. o.y0 .. " = " .. i.a .. " & ~" .. i.sel .. ";\nassign " .. o.y1 .. " = " .. i.a .. " & " .. i.sel .. ";"
	end,
}
T.HALF_ADDER = {
	ins = { { "a", 1 }, { "b", 1 } },
	outs = { { "s", 1 }, { "c", 1 } },
	category = "Arithmetic",
	hdl = function(_n, i, o)
		return "assign " .. o.s .. " = " .. i.a .. " ^ " .. i.b .. ";\nassign " .. o.c .. " = " .. i.a .. " & " .. i.b .. ";"
	end,
}
T.FULL_ADDER = {
	ins = { { "a", 1 }, { "b", 1 }, { "cin", 1 } },
	outs = { { "s", 1 }, { "cout", 1 } },
	category = "Arithmetic",
	hdl = function(_n, i, o)
		return "assign {" .. o.cout .. ", " .. o.s .. "} = " .. i.a .. " + " .. i.b .. " + " .. i.cin .. ";"
	end,
}
T.DFF = {
	ins = { { "d", 1 }, { "clk", 1 }, { "rst", 1 } },
	outs = { { "q", 1 } },
	category = "Sequential",
	seq = true,
	hdl = function(n, i, o)
		return "ohm_dff " .. n .. "_u(.clk(" .. i.clk .. "), .d(" .. i.d .. "), .rst(" .. i.rst .. "), .q(" .. o.q .. "));"
	end,
}
T.TFF = {
	ins = { { "t", 1 }, { "clk", 1 }, { "rst", 1 } },
	outs = { { "q", 1 } },
	category = "Sequential",
	seq = true,
	regOut = true,
	hdl = function(_n, i, o)
		return "always @(posedge "
			.. i.clk
			.. ") begin if ("
			.. i.rst
			.. ") "
			.. o.q
			.. " <= 1'b0; else if ("
			.. i.t
			.. ") "
			.. o.q
			.. " <= ~"
			.. o.q
			.. "; end"
	end,
}
T.REG4 = {
	ins = { { "d", 4 }, { "en", 1 }, { "clk", 1 }, { "rst", 1 } },
	outs = { { "q", 4 } },
	category = "Sequential",
	seq = true,
	hdl = function(n, i, o)
		return "ohm_reg #(.W(4)) " .. n .. "_u(.clk(" .. i.clk .. "), .en(" .. i.en .. "), .rst(" .. i.rst .. "), .d(" .. i.d .. "), .q(" .. o.q .. "));"
	end,
}
T.COUNTER4 = {
	ins = { { "en", 1 }, { "clk", 1 }, { "rst", 1 } },
	outs = { { "q", 4 }, { "carry", 1 } },
	category = "Sequential",
	seq = true,
	hdl = function(n, i, o)
		return "ohm_counter #(.W(4)) "
			.. n
			.. "_u(.clk("
			.. i.clk
			.. "), .en("
			.. i.en
			.. "), .rst("
			.. i.rst
			.. "), .q("
			.. o.q
			.. "), .carry("
			.. o.carry
			.. "));"
	end,
}
T.ADDER4 = {
	ins = { { "a", 4 }, { "b", 4 }, { "cin", 1 } },
	outs = { { "s", 4 }, { "cout", 1 } },
	category = "Arithmetic",
	hdl = function(n, i, o)
		return "ohm_adder #(.W(4)) " .. n .. "_u(.a(" .. i.a .. "), .b(" .. i.b .. "), .cin(" .. i.cin .. "), .s(" .. o.s .. "), .cout(" .. o.cout .. "));"
	end,
}
T.RAM16x4 = {
	ins = { { "addr", 4 }, { "din", 4 }, { "we", 1 }, { "clk", 1 } },
	outs = { { "dout", 4 } },
	category = "Memory",
	seq = true,
	hdl = function(n, i, o)
		return "ohm_ram #(.AW(4), .DW(4)) "
			.. n
			.. "_u(.clk("
			.. i.clk
			.. "), .we("
			.. i.we
			.. "), .addr("
			.. i.addr
			.. "), .din("
			.. i.din
			.. "), .dout("
			.. o.dout
			.. "));"
	end,
}
T.DECODER2 = {
	ins = { { "a", 2 }, { "en", 1 } },
	outs = { { "y", 4 } },
	category = "Blocks",
	hdl = function(n, i, o)
		return "ohm_decoder2 " .. n .. "_u(.a(" .. i.a .. "), .en(" .. i.en .. "), .y(" .. o.y .. "));"
	end,
}
T.HEX7 = {
	ins = { { "d", 4 } },
	outs = { { "seg", 7 } },
	category = "Blocks",
	hdl = function(n, i, o)
		return "ohm_hex7 " .. n .. "_u(.d(" .. i.d .. "), .seg(" .. o.seg .. "));"
	end,
}
-- bus helpers: pack 4 single bits into a 4-bit bus and back
T.PACK4 = {
	ins = { { "b0", 1 }, { "b1", 1 }, { "b2", 1 }, { "b3", 1 } },
	outs = { { "y", 4 } },
	category = "Bus",
	hdl = function(_n, i, o)
		return "assign " .. o.y .. " = {" .. i.b3 .. ", " .. i.b2 .. ", " .. i.b1 .. ", " .. i.b0 .. "};"
	end,
}
T.SPLIT4 = {
	ins = { { "a", 4 } },
	outs = { { "b0", 1 }, { "b1", 1 }, { "b2", 1 }, { "b3", 1 } },
	category = "Bus",
	hdl = function(_n, i, o)
		return string.format("assign %s = %s[0];\nassign %s = %s[1];\nassign %s = %s[2];\nassign %s = %s[3];", o.b0, i.a, o.b1, i.a, o.b2, i.a, o.b3, i.a)
	end,
}
T.ALU8 = {
	ins = { { "op", 4 }, { "a", 8 }, { "b", 8 } },
	outs = { { "y", 8 }, { "carry", 1 }, { "zero", 1 } },
	category = "CPU",
	hdl = function(n, i, o)
		return "ohm8_alu "
			.. n
			.. "_u(.op("
			.. i.op
			.. "), .a("
			.. i.a
			.. "), .b("
			.. i.b
			.. "), .y("
			.. o.y
			.. "), .carry("
			.. o.carry
			.. "), .zero("
			.. o.zero
			.. "));"
	end,
}

Graph.MaxNodes = 200
Graph.MaxEdges = 400

function Graph.New()
	return { nextId = 1, nodes = {}, edges = {} }
end

function Graph.AddNode(g, typeName: string, x: number, y: number, label: string?)
	if not T[typeName] then return nil, "Unknown block type" end
	local count = 0
	for _ in pairs(g.nodes) do
		count += 1
	end
	if count >= Graph.MaxNodes then return nil, "Too many blocks" end
	local id = "n" .. g.nextId
	g.nextId += 1
	g.nodes[id] =
		{ id = id, type = typeName, x = x, y = y, label = label or (T[typeName].io and (typeName:sub(1, 1) .. g.nextId - 1)) or nil, value = 0, period = 2 }
	return g.nodes[id]
end

function Graph.RemoveNode(g, id: string)
	g.nodes[id] = nil
	for k, e in pairs(g.edges) do
		if e.from == id or e.to == id then g.edges[k] = nil end
	end
end

-- Rename an INPUT/OUTPUT/CLOCK block. Names become HDL port names, so they must be identifiers and unique.
function Graph.SetLabel(g, id: string, label: string): (boolean, string?)
	local n = g.nodes[id]
	if not n or not T[n.type].io then return false, "Only I/O blocks have names" end
	label = string.gsub(label, "^%s+", "")
	label = string.gsub(label, "%s+$", "")
	if not string.match(label, "^[%a_][%w_]*$") then return false, "Use letters, digits and _ (start with a letter)" end
	if #label > 16 then return false, "Names are at most 16 characters" end
	for oid, o in pairs(g.nodes) do
		if oid ~= id and o.label == label then return false, "Another block is already called " .. label end
	end
	n.label = label
	return true
end

local function portWidth(typeName, port, isOut)
	for _, p in ipairs(isOut and T[typeName].outs or T[typeName].ins) do
		if p[1] == port then return p[2] end
	end
	return nil
end

-- Connect output port of `from` to input port of `to`. One driver per input.
function Graph.Connect(g, from: string, fromPort: string, to: string, toPort: string)
	local a, b = g.nodes[from], g.nodes[to]
	if not a or not b then return nil, "Missing block" end
	local wa, wb = portWidth(a.type, fromPort, true), portWidth(b.type, toPort, false)
	if not wa or not wb then return nil, "Unknown port" end
	if wa ~= wb then return nil, string.format("Width mismatch: %s is %d bit, %s is %d bit", fromPort, wa, toPort, wb) end
	for k, e in pairs(g.edges) do
		if e.to == to and e.toPort == toPort then g.edges[k] = nil end
	end
	local count = 0
	for _ in pairs(g.edges) do
		count += 1
	end
	if count >= Graph.MaxEdges then return nil, "Too many connections" end
	local key = from .. ":" .. fromPort .. ">" .. to .. ":" .. toPort
	g.edges[key] = { from = from, fromPort = fromPort, to = to, toPort = toPort }
	return g.edges[key]
end

local function sanitize(s: string): string
	return (string.gsub(s, "[^%w_]", "_"))
end

-- Compile to VeriLite. Returns source, portMap { nodeId -> signal name }, clocks list.
function Graph.ToHDL(g)
	local lines = {}
	local decls = {}
	local ports, portMap, clocks = {}, {}, {}
	local ids = {}
	for id in pairs(g.nodes) do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return tonumber(string.sub(a, 2)) < tonumber(string.sub(b, 2))
	end)
	local driver = {}
	for _, e in pairs(g.edges) do
		driver[e.to .. ":" .. e.toPort] = e
	end
	local function outName(id, port)
		return id .. "_" .. port
	end
	for _, id in ipairs(ids) do
		local n = g.nodes[id]
		local def = T[n.type]
		if def.io == "in" or def.io == "clock" then
			local name = sanitize(n.label or id)
			table.insert(ports, "input " .. name)
			portMap[id] = name
			if def.io == "clock" then table.insert(clocks, { id = id, name = name, period = n.period or 2 }) end
			table.insert(decls, "wire " .. outName(id, "y") .. ";")
			table.insert(lines, "assign " .. outName(id, "y") .. " = " .. name .. ";")
		elseif def.io == "out" then
			local name = sanitize(n.label or id)
			table.insert(ports, "output " .. name)
			portMap[id] = name
		else
			for _, p in ipairs(def.outs) do
				local w = p[2]
				table.insert(decls, (def.regOut and "reg " or "wire ") .. (w > 1 and ("[" .. (w - 1) .. ":0] ") or "") .. outName(id, p[1]) .. ";")
			end
		end
	end
	for _, id in ipairs(ids) do
		local n = g.nodes[id]
		local def = T[n.type]
		local ins = {}
		for _, p in ipairs(def.ins) do
			local e = driver[id .. ":" .. p[1]]
			ins[p[1]] = e and outName(e.from, e.fromPort) or (p[2] .. "'d0")
		end
		if def.io == "out" then
			table.insert(lines, "assign " .. portMap[id] .. " = " .. ins.a .. ";")
		elseif def.hdl then
			local outs = {}
			for _, p in ipairs(def.outs) do
				outs[p[1]] = outName(id, p[1])
			end
			table.insert(lines, def.hdl(id, ins, outs))
		end
	end
	local body = "module circuit("
		.. table.concat(ports, ", ")
		.. ");\n  "
		.. table.concat(decls, "\n  ")
		.. "\n  "
		.. table.concat(lines, "\n  ")
		.. "\nendmodule\n"
	local lib = Lib.ResolveFor(body)
	return lib .. "\n" .. body, portMap, clocks
end

function Graph.Compile(g)
	local src, portMap, clocks = Graph.ToHDL(g)
	local sim, design, errs = VL.Compile(src, "circuit")
	return sim, design, errs, portMap, clocks, src
end

-- Truth table for purely combinational graphs with up to 8 inputs.
function Graph.TruthTable(g)
	local sim, _, errs, portMap = Graph.Compile(g)
	if not sim then return nil, errs end
	local ins, outs = {}, {}
	for id, n in pairs(g.nodes) do
		local def = T[n.type]
		if def.io == "in" then table.insert(ins, { id = id, name = portMap[id] }) end
		if def.io == "out" then table.insert(outs, { id = id, name = portMap[id] }) end
		if def.seq or def.io == "clock" then
			return nil, { { line = 0, msg = "Truth tables need a purely combinational circuit (no clocks or flip-flops)" } }
		end
	end
	if #ins > 8 then return nil, { { line = 0, msg = "Truth table limited to 8 inputs" } } end
	table.sort(ins, function(a, b)
		return a.name < b.name
	end)
	table.sort(outs, function(a, b)
		return a.name < b.name
	end)
	local rows = {}
	for v = 0, 2 ^ #ins - 1 do
		for i, inp in ipairs(ins) do
			sim:Set(inp.name, bit32.extract(v, #ins - i, 1))
		end
		local ok, err = sim:Advance(1)
		if not ok then return nil, { err } end
		local row = { ins = {}, outs = {} }
		for i in ipairs(ins) do
			row.ins[i] = bit32.extract(v, #ins - i, 1)
		end
		for i, o in ipairs(outs) do
			row.outs[i] = sim:Get(o.name)
		end
		table.insert(rows, row)
	end
	local inNames, outNames = {}, {}
	for i, x in ipairs(ins) do
		inNames[i] = x.name
	end
	for i, x in ipairs(outs) do
		outNames[i] = x.name
	end
	return { inputs = inNames, outputs = outNames, rows = rows }
end

function Graph.Serialize(g)
	local nodes, edges = {}, {}
	for _, n in pairs(g.nodes) do
		table.insert(nodes, { n.id, n.type, n.x, n.y, n.label, n.period })
	end
	for _, e in pairs(g.edges) do
		table.insert(edges, { e.from, e.fromPort, e.to, e.toPort })
	end
	return { v = 1, n = nodes, e = edges }
end

function Graph.Deserialize(data)
	local g = Graph.New()
	if typeof(data) ~= "table" then return g end
	local map = {}
	for i, row in ipairs(typeof(data.n) == "table" and data.n or {}) do
		if i > Graph.MaxNodes then break end
		if typeof(row) == "table" and typeof(row[2]) == "string" and T[row[2]] then
			local label = typeof(row[5]) == "string" and string.sub(sanitize(row[5]), 1, 16) or nil
			local n = Graph.AddNode(g, row[2], tonumber(row[3]) or 0, tonumber(row[4]) or 0, label)
			if n then
				n.period = math.clamp(tonumber(row[6]) or 2, 2, 64)
				map[row[1]] = n.id
			end
		end
	end
	for i, row in ipairs(typeof(data.e) == "table" and data.e or {}) do
		if i > Graph.MaxEdges then break end
		if typeof(row) == "table" and map[row[1]] and map[row[3]] and typeof(row[2]) == "string" and typeof(row[4]) == "string" then
			Graph.Connect(g, map[row[1]], row[2], map[row[3]], row[4])
		end
	end
	return g
end

return Graph
