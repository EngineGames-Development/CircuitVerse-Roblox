return function(OW)
	local Model = require(OW.Simulation.CircuitModel)
	local Runner = require(OW.Simulation.BenchRunner)
	local FS = require(OW.Simulation.VirtualFS)
	local Shell = require(OW.Simulation.PiShell)

	-- LED + resistor from a board pin to the board's GND
	local function ledOnPin(c, board, pin)
		Model.AddComponent(c, "resistor", 5, 3, 0, { resistance = 220 }) -- col 5 -> col 8
		local led = Model.AddComponent(c, "led_red", 8, 4, 0) -- A=8 K=9
		Model.AddWire(c, board.id .. ":" .. pin, "5,2", 3)
		Model.AddWire(c, "9,2", board.id .. ":GND", 2)
		return led
	end

	local function run(r, seconds, fn)
		local t = 0
		while t < seconds do
			r:Tick(0.05)
			t += 0.05
			if fn then fn(t) end
		end
	end

	return {
		["Uno blink toggles a real LED"] = function(t)
			local c = Model.New()
			local board = Model.AddComponent(c, "board_uno", 0, 0, 0)
			local led = ledOnPin(c, board, "D13")
			local r = Runner.new(c)
			local ok, errs = r:LoadProgram(
				"clite",
				[[
void setup() { pinMode(13, OUTPUT); }
void loop() { digitalWrite(13, HIGH); delay(500); digitalWrite(13, LOW); delay(500); }
]]
			)
			t.ok(ok, errs and errs[1].msg)
			r:StartProgram()
			local toggles, last = 0, nil
			run(r, 3, function()
				local on = r.solver:State(led.id).on
				if last ~= nil and on ~= last then
					toggles += 1
				end
				last = on
			end)
			t.ok(toggles >= 5 and toggles <= 7, "expected ~6 toggles in 3 s, got " .. toggles)
		end,
		["analogRead follows a potentiometer divider"] = function(t)
			local c = Model.New()
			local board = Model.AddComponent(c, "board_uno", 0, 0, 0)
			Model.AddComponent(c, "potentiometer", 10, 3, 0, { position = 0.25 }) -- A=10 W=11 B=12
			Model.AddWire(c, board.id .. ":5V", "12,2", 1)
			Model.AddWire(c, board.id .. ":GND", "10,2", 2)
			Model.AddWire(c, board.id .. ":A0", "11,2", 3)
			local r = Runner.new(c)
			local ok, errs =
				r:LoadProgram("clite", "int v; void setup() { Serial.begin(9600); } void loop() { v = analogRead(A0); Serial.println(v); delay(100); }")
			t.ok(ok, errs and errs[1].msg)
			r:StartProgram()
			run(r, 0.3)
			local last = tonumber(r.serialOut[#r.serialOut].text)
			-- wiper at 25 % from A (GND) => ~1.25 V => ~256 counts
			t.ok(last and math.abs(last - 256) < 6, "analogRead = " .. tostring(last))
		end,
		["Pi PyLite drives GPIO17"] = function(t)
			local c = Model.New()
			local board = Model.AddComponent(c, "board_pi", 0, 0, 0)
			local led = ledOnPin(c, board, "GPIO17")
			local r = Runner.new(c)
			r.fs = FS.new()
			local ok, errs = r:LoadProgram("pylite", "import gpio, time\ngpio.setup(17, gpio.OUT)\ngpio.output(17, 1)\ntime.sleep(1)\nprint('ok')\n")
			t.ok(ok, errs and errs[1].msg)
			r:StartProgram()
			run(r, 0.5)
			t.ok(r.solver:State(led.id).on, "LED on at 3.3 V")
			run(r, 1)
			t.eq(r.rt.status, "finished")
			t.eq(r.serialOut[1].text, "ok")
		end,
		["ultrasonic distance via pulseIn"] = function(t)
			local c = Model.New()
			local board = Model.AddComponent(c, "board_uno", 0, 0, 0)
			local us = Model.AddComponent(c, "ultrasonic", 10, 3, 0, { distance = 40 }) -- VCC 10 TRIG 11 ECHO 12 GND 13
			Model.AddWire(c, board.id .. ":5V", "10,2", 1)
			Model.AddWire(c, board.id .. ":GND", "13,2", 2)
			Model.AddWire(c, board.id .. ":D9", "11,2", 3)
			Model.AddWire(c, board.id .. ":D10", "12,2", 4)
			local r = Runner.new(c)
			local ok, errs = r:LoadProgram(
				"clite",
				[[
void setup() { pinMode(9, OUTPUT); pinMode(10, INPUT); Serial.begin(9600); }
void loop() {
  digitalWrite(9, HIGH); delayMicroseconds(10); digitalWrite(9, LOW);
  long d = pulseIn(10, HIGH);
  Serial.println(d * 0.0343 / 2);
  delay(100);
}
]]
			)
			t.ok(ok, errs and errs[1].msg)
			r:StartProgram()
			run(r, 0.4)
			local v = tonumber(r.serialOut[#r.serialOut].text)
			t.ok(v and math.abs(v - 40) < 1, "distance " .. tostring(v))
			t.ok(us ~= nil)
		end,
		["pulseIn LOW on an ultrasonic echo times out to 0"] = function(t)
			local c = Model.New()
			local board = Model.AddComponent(c, "board_uno", 0, 0, 0)
			Model.AddComponent(c, "ultrasonic", 10, 3, 0, { distance = 40 })
			Model.AddWire(c, board.id .. ":5V", "10,2", 1)
			Model.AddWire(c, board.id .. ":GND", "13,2", 2)
			Model.AddWire(c, board.id .. ":D9", "11,2", 3)
			Model.AddWire(c, board.id .. ":D10", "12,2", 4)
			local r = Runner.new(c)
			local ok, errs = r:LoadProgram(
				"clite",
				[[
void setup() { pinMode(9, OUTPUT); pinMode(10, INPUT); Serial.begin(9600); }
void loop() {
  digitalWrite(9, HIGH); delayMicroseconds(10); digitalWrite(9, LOW);
  Serial.println(pulseIn(10, LOW));
  Serial.println(pulseIn(10, HIGH));
  delay(100);
}
]]
			)
			t.ok(ok, errs and errs[1].msg)
			r:StartProgram()
			run(r, 0.3)
			t.eq(r.serialOut[1].text, "0", "LOW pulse times out")
			-- the trigger was not consumed by the LOW call, so the HIGH call still sees the echo
			t.ok(math.abs((tonumber(r.serialOut[2].text) or 0) - 2332) <= 1, "HIGH pulse " .. tostring(r.serialOut[2].text))
		end,
		["LCD over I2C shows text"] = function(t)
			local c = Model.New()
			local board = Model.AddComponent(c, "board_uno", 0, 0, 0)
			Model.AddComponent(c, "lcd1602", 10, 3, 0) -- GND 10 VCC 11 SDA 12 SCL 13
			Model.AddWire(c, board.id .. ":GND", "10,2", 2)
			Model.AddWire(c, board.id .. ":5V", "11,2", 1)
			Model.AddWire(c, board.id .. ":A4", "12,2", 3)
			Model.AddWire(c, board.id .. ":A5", "13,2", 4)
			local r = Runner.new(c)
			local ok, errs = r:LoadProgram("clite", 'void setup() { lcd.begin(); lcd.setCursor(0, 1); lcd.print("Temp "); lcd.print(21); } void loop() {}')
			t.ok(ok, errs and errs[1].msg)
			r:StartProgram()
			run(r, 0.2)
			t.ok(r.rt.status ~= "error", r.rt.error and r.rt.error.msg)
			t.eq(r.lcd.lines[2], "Temp 21")
		end,
		["FPGA counter drives on-board LEDs"] = function(t)
			local c = Model.New()
			Model.AddComponent(c, "board_fpga", 0, 0, 0)
			local r = Runner.new(c)
			local ok, errs = r:LoadProgram(
				"verilite",
				[[
module top(input clk, input [7:0] sw, output [7:0] led);
  reg [7:0] n;
  always @(posedge clk) n <= n + 1;
  assign led = n ^ sw;
endmodule
]]
			)
			t.ok(ok, errs and errs[1].msg)
			r.fpgaIO.clockHz = 100
			r:StartProgram()
			run(r, 1)
			t.ok(r.fpgaIO.led >= 95 and r.fpgaIO.led <= 105, "led = " .. r.fpgaIO.led)
		end,
		["Pi shell basics"] = function(t)
			local fs = FS.new()
			local sh = Shell.new(fs, nil)
			sh:Exec("mkdir projects")
			sh:Exec("cd projects")
			t.eq(sh:Exec("pwd").lines[1], "/home/volta/projects")
			sh:Exec("echo hello world > notes.txt")
			t.eq(sh:Exec("cat notes.txt").lines[1], "hello world")
			t.ok(string.find(sh:Exec("ls").lines[1], "notes.txt", 1, true), "ls lists file")
			local r = sh:Exec("python ../blink.py")
			t.ok(r.run and string.find(r.run.source, "gpio"), "python returns run request")
			t.ok(string.find(sh:Exec("nonsense").lines[1], "not found"), "unknown command")
		end,
	}
end
