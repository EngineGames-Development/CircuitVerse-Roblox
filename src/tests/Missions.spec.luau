-- Reference solutions: proves missions are solvable and that MissionChecks accept working designs
-- (and reject broken ones).
return function(OW)
	local Missions = require(OW.Content.Missions)
	local Checks = require(OW.Content.MissionChecks)
	local Model = require(OW.Simulation.CircuitModel)
	local Graph = require(OW.Simulation.LogicGraph)
	local Solder = require(OW.Simulation.SolderModel)
	local Pcb = require(OW.Simulation.PcbModel)

	local function run(id, state)
		local ok, results = Checks.Run(Missions.ById[id], state)
		local msgs = {}
		for _, r in ipairs(results) do
			table.insert(msgs, (r.ok and "ok: " or "FAIL: ") .. r.text)
		end
		return ok, table.concat(msgs, " | ")
	end

	local function ledCircuit(resistance)
		local c = Model.New()
		Model.AddWire(c, "PSU:+", "1,1", 1)
		Model.AddWire(c, "PSU:-", "1,0", 2)
		Model.AddWire(c, "2,1", "5,2", 1)
		Model.AddComponent(c, "resistor", 5, 3, 0, { resistance = resistance })
		Model.AddComponent(c, "led_red", 8, 4, 0)
		Model.AddWire(c, "9,2", "3,0", 2)
		return c
	end

	local function fpga(src)
		return { code = { verilite = src } }
	end

	return {
		["t0_first_light accepts LED + resistor"] = function(t)
			local ok, msg = run("t0_first_light", { circuit = Model.Serialize(ledCircuit(220)) })
			t.ok(ok, msg)
		end,
		["t0_first_light rejects an open loop"] = function(t)
			local c = ledCircuit(220)
			for id, w in pairs(c.wires) do
				if w.a == "9,2" or w.b == "9,2" then c.wires[id] = nil end
			end
			local ok = run("t0_first_light", { circuit = Model.Serialize(c) })
			t.ok(not ok, "an LED with nothing on its cathode must not pass")
		end,
		["t0_ohms_law current window"] = function(t)
			local ok, msg = run("t0_ohms_law", { circuit = Model.Serialize(ledCircuit(330)) })
			t.ok(ok, msg)
			local bad = run("t0_ohms_law", { circuit = Model.Serialize(ledCircuit(100)) })
			t.ok(not bad, "100 ohm gives too much current")
		end,
		["t0_button inputControls"] = function(t)
			local c = Model.New()
			Model.AddWire(c, "PSU:+", "1,1", 1)
			Model.AddWire(c, "PSU:-", "1,0", 2)
			Model.AddComponent(c, "button", 3, 6, 0) -- A1 (3,6) B1 (5,6) A2 (3,7) B2 (5,7)
			Model.AddWire(c, "3,2", "2,1", 1) -- + rail -> A side (top strip col 3)
			Model.AddComponent(c, "resistor", 5, 3, 0, { resistance = 220 }) -- col 5 top -> col 8
			Model.AddComponent(c, "led_red", 8, 4, 0)
			Model.AddWire(c, "9,2", "4,0", 2)
			local ok, msg = run("t0_button", { circuit = Model.Serialize(c) })
			t.ok(ok, msg)
		end,
		["t3_blink with CLite"] = function(t)
			local c = Model.New()
			local b = Model.AddComponent(c, "board_uno", 0, 0, 0)
			Model.AddComponent(c, "resistor", 5, 3, 0, { resistance = 220 })
			Model.AddComponent(c, "led_red", 8, 4, 0)
			Model.AddWire(c, b.id .. ":D13", "5,2", 3)
			Model.AddWire(c, "9,2", b.id .. ":GND", 2)
			local code = "void setup(){ pinMode(13, OUTPUT); }\nvoid loop(){ digitalWrite(13, HIGH); delay(500); digitalWrite(13, LOW); delay(500); }"
			local ok, msg = run("t3_blink", { circuit = Model.Serialize(c), code = { clite = code } })
			t.ok(ok, msg)
			local fast = run("t3_blink", { circuit = Model.Serialize(c), code = { clite = string.gsub(code, "500", "100") } })
			t.ok(not fast, "5 Hz should fail the 1 Hz mission")
		end,
		["t5_half_adder truth table"] = function(t)
			local g = Graph.New()
			local a = Graph.AddNode(g, "INPUT", 0, 0, "a")
			local b = Graph.AddNode(g, "INPUT", 0, 1, "b")
			local x = Graph.AddNode(g, "XOR", 1, 0)
			local n = Graph.AddNode(g, "AND", 1, 1)
			local s = Graph.AddNode(g, "OUTPUT", 2, 0, "sum")
			local c = Graph.AddNode(g, "OUTPUT", 2, 1, "carry")
			for _, e in ipairs({ { a, x, "a" }, { b, x, "b" }, { a, n, "a" }, { b, n, "b" } }) do
				Graph.Connect(g, e[1].id, "y", e[2].id, e[3])
			end
			Graph.Connect(g, x.id, "y", s.id, "a")
			Graph.Connect(g, n.id, "y", c.id, "a")
			local ok, msg = run("t5_half_adder", { graph = Graph.Serialize(g) })
			t.ok(ok, msg)
		end,
		["t5_alu countdown program"] = function(t)
			local asm = "        LDI #3\nloop:   OUT\n        SUB one\n        JZ done\n        JMP loop\ndone:   OUT\n        HLT\none:    .byte 1\n"
			local ok, msg = run("t5_alu", { code = { asm = asm } })
			t.ok(ok, msg)
		end,
		["t5_fib program"] = function(t)
			local asm = [[
        LDI #1
        STA a
        LDI #2
        STA b
        LDA a
        OUT
loop:   LDA b
        OUT
        ADD a
        JC done
        STA c
        LDA b
        STA a
        LDA c
        STA b
        SUB lim
        JZ last
        JMP loop
last:   LDA b
        OUT
done:   HLT
a:      .byte 0
b:      .byte 0
c:      .byte 0
lim:    .byte 13
]]
			local ok, msg = run("t5_fib", { code = { asm = asm } })
			t.ok(ok, msg)
		end,
		["t6_led / counter / divider / fsm / seven / datapath"] = function(t)
			local ok, msg = run("t6_led", fpga("module top(input clk, input [7:0] sw, output [7:0] led); assign led = ~sw; endmodule"))
			t.ok(ok, "led: " .. msg)
			ok, msg = run(
				"t6_counter",
				fpga("module top(input clk, input [3:0] btn, output reg [7:0] led); always @(posedge clk) if (btn[0]) led <= 0; else led <= led + 1; endmodule")
			)
			t.ok(ok, "counter: " .. msg)
			ok, msg = run(
				"t6_divider",
				fpga([[
module top(input clk, input [3:0] btn, output [7:0] led);
  reg [2:0] c;
  always @(posedge clk) if (btn[0]) c <= 0; else c <= c + 1;
  assign led = {7'd0, c[2]};
endmodule]])
			)
			t.ok(ok, "divider: " .. msg)
			ok, msg = run(
				"t6_fsm",
				fpga([[
module top(input clk, input [3:0] btn, output reg [7:0] led);
  reg [1:0] s; reg [2:0] n;
  always @(posedge clk) begin
    if (btn[0]) begin s <= 0; n <= 0; end
    else begin
      n <= n + 1;
      if (s == 0 && n == 3) begin s <= 1; n <= 0; end
      if (s == 1 && n == 1) begin s <= 2; n <= 0; end
      if (s == 2 && n == 3) begin s <= 0; n <= 0; end
    end
  end
  always @(*) case (s) 2'd0: led = 1; 2'd1: led = 2; default: led = 4; endcase
endmodule]])
			)
			t.ok(ok, "fsm: " .. msg)
			ok, msg = run("t6_seven", fpga("module top(input clk, input [7:0] sw, output [6:0] seg); ohm_hex7 d(.d(sw[3:0]), .seg(seg)); endmodule"))
			t.ok(ok, "seven: " .. msg)
			ok, msg = run(
				"t8_fpga_datapath",
				fpga([[
module top(input clk, input [3:0] btn, input [7:0] sw, output reg [7:0] led);
  always @(posedge clk) if (btn[0]) led <= 0; else if (btn[1]) led <= led + sw;
endmodule]])
			)
			t.ok(ok, "datapath: " .. msg)
		end,
		["t1 soldering session to passing board"] = function(t)
			local s = Solder.NewSession("led_practice", false)
			for id in pairs(s.parts) do
				Solder.Place(s, id, 0)
			end
			for _, jid in ipairs(s.order) do
				local ok, err = Solder.Solder(s, jid, 1.6, 1.25)
				t.ok(ok, tostring(err))
			end
			local passed, problems = Solder.Test(s)
			t.ok(passed, table.concat(problems, "; "))
			local ok, msg = run("t1_first_joint", { solder = Solder.Summary(s) })
			t.ok(ok, msg)
			-- a cold joint (too short) must be caught
			local s2 = Solder.NewSession("led_practice", false)
			for id in pairs(s2.parts) do
				Solder.Place(s2, id, 0)
			end
			for i, jid in ipairs(s2.order) do
				Solder.Solder(s2, jid, i == 1 and 0.2 or 1.6, 1.25)
			end
			t.ok(not Solder.Test(s2), "cold joint should fail the test")
		end,
		["t7 indicator PCB routed and DRC clean"] = function(t)
			local d = Pcb.New("indicator")
			Pcb.PlacePart(d, "J1", 2, 9, 0) -- pads (2,9) (3,9)
			Pcb.PlacePart(d, "R1", 2, 3, 0) -- (2,3) (6,3)
			Pcb.PlacePart(d, "D1", 12, 3, 0) -- (12,3) (14,3)
			Pcb.AddTrace(d, "T", 2, 3, 2, 9) -- VIN: R1.1 (2,3) down to J1.1 (2,9)
			Pcb.AddTrace(d, "T", 6, 3, 12, 3) -- LED_A: R1.2 -> D1.1
			Pcb.AddTrace(d, "T", 14, 3, 14, 11) -- GND: D1.2 down,
			Pcb.AddTrace(d, "T", 14, 11, 4, 11) -- along the bottom,
			Pcb.AddTrace(d, "T", 4, 11, 4, 10) -- and up to J1.2 (3,9) keeping clear of VIN
			Pcb.AddTrace(d, "T", 4, 10, 3, 9)
			local a = Pcb.Analyze(d)
			t.eq(a.unrouted, 0, "unrouted " .. table.concat(a.unroutedList, "; "))
			t.eq(a.drcErrors, 0, a.errors[1] and a.errors[1].text or "")
			local ok = Pcb.Manufacture(d)
			t.ok(ok, "manufacture")
			local res = run("t7_indicator_pcb", { pcbResult = { template = "indicator", unrouted = 0, drcErrors = 0, layers = 1, manufactured = true } })
			t.ok(res, "mission check")
		end,
	}
end
