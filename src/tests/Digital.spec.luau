return function(OW)
	local Graph = require(OW.Simulation.LogicGraph)
	local VL = require(OW.Languages.VeriLite)
	local Lib = require(OW.Languages.HdlLibrary)
	local Asm = require(OW.Languages.Ohm8Assembler)

	return {
		["I/O blocks can be renamed to mission port names"] = function(t)
			local g = Graph.New()
			local a = Graph.AddNode(g, "INPUT", 0, 0)
			local b = Graph.AddNode(g, "INPUT", 0, 1)
			local x = Graph.AddNode(g, "XOR", 1, 0)
			t.eq(a.label, "I1", "default label")
			t.ok(Graph.SetLabel(g, a.id, " a "), "rename trims spaces")
			t.eq(a.label, "a")
			t.ok(not Graph.SetLabel(g, b.id, "a"), "duplicate rejected")
			t.ok(not Graph.SetLabel(g, b.id, "1b"), "must start with a letter")
			t.ok(not Graph.SetLabel(g, b.id, "b-c"), "identifier characters only")
			t.ok(not Graph.SetLabel(g, b.id, string.rep("x", 17)), "16 characters max")
			t.ok(not Graph.SetLabel(g, x.id, "gate"), "gates have no name")
			t.ok(Graph.SetLabel(g, b.id, "b"))
			-- names survive the round trip the server does
			local back = Graph.Deserialize(Graph.Serialize(g))
			local names = {}
			for _, n in pairs(back.nodes) do
				if n.label then names[n.label] = true end
			end
			t.ok(names.a and names.b, "labels survive serialize/deserialize")
		end,
		["half adder truth table from gates"] = function(t)
			local g = Graph.New()
			local a = Graph.AddNode(g, "INPUT", 0, 0, "a")
			local b = Graph.AddNode(g, "INPUT", 0, 1, "b")
			local x = Graph.AddNode(g, "XOR", 1, 0)
			local n = Graph.AddNode(g, "AND", 1, 1)
			local s = Graph.AddNode(g, "OUTPUT", 2, 0, "sum")
			local c = Graph.AddNode(g, "OUTPUT", 2, 1, "carry")
			Graph.Connect(g, a.id, "y", x.id, "a")
			Graph.Connect(g, b.id, "y", x.id, "b")
			Graph.Connect(g, a.id, "y", n.id, "a")
			Graph.Connect(g, b.id, "y", n.id, "b")
			Graph.Connect(g, x.id, "y", s.id, "a")
			Graph.Connect(g, n.id, "y", c.id, "a")
			local tt, err = Graph.TruthTable(g)
			t.ok(tt, err and err[1].msg)
			-- rows: ab = 00, 01, 10, 11 ; outputs sorted: carry, sum
			t.eq(tt.rows[2].outs[2], 1, "0+1 sum")
			t.eq(tt.rows[4].outs[1], 1, "1+1 carry")
			t.eq(tt.rows[4].outs[2], 0, "1+1 sum")
		end,
		["graph with flip-flop counts via library"] = function(t)
			local g = Graph.New()
			local clk = Graph.AddNode(g, "CLOCK", 0, 0, "clk")
			local one = Graph.AddNode(g, "CONST1", 0, 1)
			local cnt = Graph.AddNode(g, "COUNTER4", 1, 0)
			local q = Graph.AddNode(g, "SPLIT4", 2, 0)
			local o = Graph.AddNode(g, "OUTPUT", 3, 0, "bit1")
			Graph.Connect(g, clk.id, "y", cnt.id, "clk")
			Graph.Connect(g, one.id, "y", cnt.id, "en")
			Graph.Connect(g, cnt.id, "q", q.id, "a")
			Graph.Connect(g, q.id, "b1", o.id, "a")
			local sim, _, errs = Graph.Compile(g)
			t.ok(sim, errs and errs[1].msg)
			sim:Clock("clk", 2)
			t.eq(sim:Get("bit1"), 1, "after 2 clocks bit1 = 1")
		end,
		["width mismatch is rejected"] = function(t)
			local g = Graph.New()
			local a = Graph.AddNode(g, "INPUT", 0, 0)
			local r = Graph.AddNode(g, "REG4", 1, 0)
			local e, err = Graph.Connect(g, a.id, "y", r.id, "d")
			t.ok(e == nil and err, "mismatch error")
		end,
		["OHM-8 CPU runs an assembled program"] = function(t)
			local prog = [[
; count down from 5, output each value, then halt
        LDI #5
loop:   OUT
        SUB one
        JZ done
        JMP loop
done:   OUT
        HLT
one:    .byte 1
]]
			local bytes, listing = Asm.Assemble(prog)
			t.ok(bytes, listing and listing[1] and listing[1].msg)
			local src = Lib.ResolveFor("ohm8_cpu")
				.. "\nmodule top(input clk, input rst, output [7:0] out, output h);\n  ohm8_cpu cpu(.clk(clk), .rst(rst), .in_port(8'd0), .out_port(out), .halted(h));\nendmodule\n"
			local sim, _, errs = VL.Compile(src, "top")
			t.ok(sim, errs and errs[1].msg)
			local mem = sim.d.signals["cpu.mem"]
			for i = 1, 256 do
				mem.mem[i] = bytes[i]
			end
			sim:Set("rst", 1)
			sim:Clock("clk", 1)
			sim:Set("rst", 0)
			local outs = {}
			local last = -1
			for _ = 1, 200 do
				local ok, err = sim:Clock("clk", 1)
				t.ok(ok, err and err.msg)
				local o = sim:Get("out")
				if o ~= last then
					table.insert(outs, o)
					last = o
				end
				if sim:Get("h") == 1 then break end
			end
			t.eq(sim:Get("h"), 1, "halted")
			t.eq(table.concat(outs, ","), "0,5,4,3,2,1,0", "outputs")
		end,
	}
end
