return function(OW)
	local Model = require(OW.Simulation.CircuitModel)
	local Solver = require(OW.Simulation.CircuitSolver)

	local function bench(v)
		local c = Model.New()
		c.bench.psuVoltage = v or 5
		return c
	end

	local function run(c, steps, dt)
		local s = Solver.new()
		s:SetCircuit(c)
		for _ = 1, steps or 1 do
			s:Step(dt or 0.005)
		end
		return s
	end

	-- top + rail (y=1) and top - rail (y=0) wired to the PSU
	local function powerRails(c)
		Model.AddWire(c, "PSU:+", "1,1", 1)
		Model.AddWire(c, "PSU:-", "1,0", 2)
	end

	return {
		["voltage divider gives V/2"] = function(t)
			local c = bench(10)
			powerRails(c)
			Model.AddWire(c, "2,1", "5,2", 1) -- + rail to column 5 top
			Model.AddComponent(c, "resistor", 5, 3, 0, { resistance = 1000 }) -- col 5 -> col 8
			Model.AddComponent(c, "resistor", 8, 4, 0, { resistance = 1000 }) -- col 8 -> col 11
			Model.AddWire(c, "11,2", "3,0", 2) -- col 11 to - rail
			local s = run(c)
			t.near(s:VoltageAt("8,6"), 5, 0.01, "mid-point")
		end,
		["LED with 220 ohm draws about 14 mA"] = function(t)
			local c = bench(5)
			powerRails(c)
			Model.AddWire(c, "2,1", "5,2", 1)
			Model.AddComponent(c, "resistor", 5, 3, 0, { resistance = 220 })
			local led = Model.AddComponent(c, "led_red", 8, 4, 0)
			Model.AddWire(c, "9,2", "3,0", 2)
			local s = run(c)
			local st = s:State(led.id)
			t.ok(st.on, "LED should be on")
			t.near(st.i, (5 - 1.8) / (220 + 15), 0.001, "LED current")
			t.ok(st.level > 0.5, "LED glows")
		end,
		["LED with a floating cathode stays dark"] = function(t)
			-- only gmin connects the cathode to anything: nanoamps, not light
			local c = bench(5)
			powerRails(c)
			Model.AddWire(c, "2,1", "5,2", 1)
			Model.AddComponent(c, "resistor", 5, 3, 0, { resistance = 220 })
			local led = Model.AddComponent(c, "led_red", 8, 4, 0)
			local s = run(c, 5)
			local st = s:State(led.id)
			t.ok(not st.on, "open loop LED must be off")
			t.ok(math.abs(st.i) < 1e-6, "no real current: " .. tostring(st.i))
			t.eq(st.level, 0, "no glow")
		end,
		["LED through 10k still visibly lit"] = function(t)
			local c = bench(5)
			powerRails(c)
			Model.AddWire(c, "2,1", "5,2", 1)
			Model.AddComponent(c, "resistor", 5, 3, 0, { resistance = 10000 })
			local led = Model.AddComponent(c, "led_red", 8, 4, 0)
			Model.AddWire(c, "9,2", "3,0", 2)
			t.ok(run(c):State(led.id).on, "0.3 mA is dim but visible")
		end,
		["LED without resistor burns out"] = function(t)
			local c = bench(5)
			powerRails(c)
			Model.AddWire(c, "2,1", "5,2", 1)
			local led = Model.AddComponent(c, "led_red", 5, 3, 0)
			Model.AddWire(c, "6,2", "3,0", 2)
			local s = run(c, 60)
			t.ok(s:State(led.id).failed ~= nil, "LED should fail")
		end,
		["reversed LED stays off"] = function(t)
			local c = bench(5)
			powerRails(c)
			Model.AddWire(c, "2,1", "5,2", 1)
			Model.AddComponent(c, "resistor", 5, 3, 0, { resistance = 220 })
			local led = Model.AddComponent(c, "led_red", 9, 4, 2) -- rotated 180: anode at col 8? K at 8
			Model.AddWire(c, "9,2", "3,0", 2)
			local s = run(c)
			t.ok(not s:State(led.id).on, "reverse LED is off")
		end,
		["RC charges to 63 percent after one tau"] = function(t)
			local c = bench(5)
			powerRails(c)
			Model.AddWire(c, "2,1", "5,2", 1)
			Model.AddComponent(c, "resistor", 5, 3, 0, { resistance = 10000 })
			Model.AddComponent(c, "capacitor_elec", 8, 4, 0, { capacitance = 100e-6 }) -- tau = 1 s
			Model.AddWire(c, "9,2", "3,0", 2)
			local s = run(c, 200, 0.005) -- 1 s
			t.near(s:VoltageAt("8,6"), 5 * (1 - math.exp(-1)), 0.08, "Vc at tau")
		end,
		["NPN switches an LED"] = function(t)
			local c = bench(5)
			powerRails(c)
			-- LED + resistor from + rail into collector; base via 1k from + rail; emitter to ground
			Model.AddWire(c, "2,1", "5,2", 1)
			Model.AddComponent(c, "resistor", 5, 3, 0, { resistance = 330 }) -- 5 -> 8
			local led = Model.AddComponent(c, "led_green", 8, 4, 0) -- A=8, K=9
			Model.AddComponent(c, "npn", 13, 8, 0) -- E=13 B=14 C=15 (bottom half)
			Model.AddWire(c, "9,3", "15,9", 3) -- LED cathode -> collector
			Model.AddWire(c, "4,1", "20,2", 1)
			Model.AddComponent(c, "resistor", 20, 3, 2, { resistance = 1000 }) -- rotated: from 20 to 17
			Model.AddWire(c, "17,4", "14,9", 4) -- -> base
			Model.AddWire(c, "13,10", "6,0", 2) -- emitter -> ground
			local s = run(c, 3)
			t.ok(s:State(led.id).on, "LED on through transistor")
			t.ok(s:State(led.id).i > 0.005, "LED current through NPN")
		end,
		["PSU current limit enters CC mode on short"] = function(t)
			local c = bench(5)
			c.bench.psuCurrentLimit = 0.2
			Model.AddWire(c, "PSU:+", "PSU:-", 1)
			local s = run(c, 2)
			local psu = s:State("PSU")
			t.eq(psu.mode, "cc", "mode")
			t.near(psu.i, 0.2, 0.01, "limited current")
		end,
		["74HC08 AND gate output"] = function(t)
			local c = bench(5)
			powerRails(c)
			local ic = Model.AddComponent(c, "ic_7408", 10, 6, 0)
			-- pin14 VCC at (10, 6) top-left; pin7 GND at (16, 7)
			Model.AddWire(c, "10,2", "8,1", 1)
			Model.AddWire(c, "16,11", "8,0", 2)
			-- 1A (10,7) and 1B (11,7) high
			Model.AddWire(c, "10,11", "9,1", 1)
			Model.AddWire(c, "11,11", "11,1", 1)
			local s = run(c, 3)
			t.near(s:PinVoltage(ic.id, "1Y"), 5, 0.3, "1Y high")
			-- 2A high, 2B low -> 2Y low
			Model.AddWire(c, "13,11", "13,1", 1)
			Model.AddWire(c, "14,11", "14,0", 2)
			s:SetCircuit(c)
			s:Step(0.005)
			s:Step(0.005)
			t.near(s:PinVoltage(ic.id, "2Y"), 0, 0.3, "2Y low")
		end,
		["ohmmeter reads series resistance"] = function(t)
			local c = bench(5)
			Model.AddComponent(c, "resistor", 5, 3, 0, { resistance = 1000 })
			Model.AddComponent(c, "resistor", 8, 4, 0, { resistance = 2200 })
			local s = run(c)
			t.near(s:MeasureResistance("5,6", "11,6"), 3200, 5, "series R")
		end,
		["555 astable oscillates"] = function(t)
			local c = bench(5)
			powerRails(c)
			local ic = Model.AddComponent(c, "timer_555", 10, 6, 0)
			-- pins: 1 GND (10,7) 2 TRIG (11,7) 3 OUT (12,7) 4 RESET (13,7) | 8 VCC (10,6) 7 DIS (11,6) 6 THR (12,6) 5 CTRL (13,6)
			Model.AddWire(c, "10,11", "10,0", 2) -- GND
			Model.AddWire(c, "10,2", "10,1", 1) -- VCC
			Model.AddWire(c, "13,11", "13,1", 1) -- RESET high
			-- R1 from VCC column top to DIS column top: VCC top col 10, use resistor 10k from col 20 top
			Model.AddWire(c, "10,3", "20,2", 1)
			Model.AddComponent(c, "resistor", 20, 3, 2, { resistance = 10000 }) -- 20 -> 17
			Model.AddWire(c, "17,4", "11,2", 3) -- to DIS
			Model.AddComponent(c, "resistor", 22, 4, 0, { resistance = 47000 }) -- 22 -> 25 R2
			Model.AddWire(c, "11,3", "22,2", 3) -- DIS -> R2
			Model.AddWire(c, "25,2", "12,2", 3) -- R2 -> THR
			Model.AddWire(c, "12,3", "11,8", 3) -- THR -> TRIG
			Model.AddComponent(c, "capacitor_elec", 26, 9, 0, { capacitance = 10e-6 }) -- + at 26 bottom, - at 27 bottom
			Model.AddWire(c, "26,10", "11,9", 3) -- cap + -> TRIG
			Model.AddWire(c, "27,10", "27,13", 2) -- cap - -> bottom - rail
			Model.AddWire(c, "1,13", "2,0", 2)
			local s = Solver.new()
			s:SetCircuit(c)
			local transitions, last = 0, nil
			for _ = 1, 600 do -- 3 s
				s:Step(0.005)
				local high = s:PinVoltage(ic.id, "OUT") > 2.5
				if last ~= nil and high ~= last then
					transitions += 1
				end
				last = high
			end
			-- f = 1.44 / ((R1 + 2 R2) C) = 1.44 / (104k * 10u) ~ 1.4 Hz => ~8 transitions in 3 s
			t.ok(transitions >= 4, "555 output toggled " .. transitions .. " times")
		end,
	}
end
