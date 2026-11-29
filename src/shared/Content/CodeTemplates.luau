-- CircuitVerse starter templates shown in the IDE "Templates" menu.
return {
	clite = {
		{
			"Blink",
			"// Blink an LED on pin 13 (add a resistor + LED from D13 to GND)\nvoid setup() {\n  pinMode(13, OUTPUT);\n}\n\nvoid loop() {\n  digitalWrite(13, HIGH);\n  delay(500);\n  digitalWrite(13, LOW);\n  delay(500);\n}\n",
		},
		{
			"Button",
			"// LED on pin 13 follows a button on pin 2 (button to GND)\nvoid setup() {\n  pinMode(2, INPUT_PULLUP);\n  pinMode(13, OUTPUT);\n}\n\nvoid loop() {\n  bool pressed = digitalRead(2) == LOW;\n  digitalWrite(13, pressed ? HIGH : LOW);\n}\n",
		},
		{
			"Fade (PWM)",
			"int level = 0;\nint step = 5;\n\nvoid setup() {\n  pinMode(9, OUTPUT);\n}\n\nvoid loop() {\n  analogWrite(9, level);\n  level += step;\n  if (level <= 0 || level >= 255) step = -step;\n  delay(20);\n}\n",
		},
		{
			"Analog monitor",
			'void setup() {\n  Serial.begin(9600);\n}\n\nvoid loop() {\n  int raw = analogRead(A0);\n  float volts = raw * 5.0 / 1023.0;\n  Serial.print("A0 = ");\n  Serial.print(volts);\n  Serial.println(" V");\n  delay(250);\n}\n',
		},
		{
			"Traffic light",
			"// red = 11, yellow = 10, green = 9\nint state = 0;\n\nvoid setup() {\n  pinMode(9, OUTPUT); pinMode(10, OUTPUT); pinMode(11, OUTPUT);\n}\n\nvoid show(int r, int y, int g) {\n  digitalWrite(11, r); digitalWrite(10, y); digitalWrite(9, g);\n}\n\nvoid loop() {\n  switch (state) {\n    case 0: show(LOW, LOW, HIGH); delay(3000); break;\n    case 1: show(LOW, HIGH, LOW); delay(1000); break;\n    case 2: show(HIGH, LOW, LOW); delay(3000); break;\n  }\n  state = (state + 1) % 3;\n}\n",
		},
		{
			"Servo sweep",
			"void setup() {}\n\nvoid loop() {\n  for (int a = 0; a <= 180; a += 10) { servoWrite(6, a); delay(60); }\n  for (int a = 180; a >= 0; a -= 10) { servoWrite(6, a); delay(60); }\n}\n",
		},
		{
			"LCD hello",
			'void setup() {\n  lcd.begin();\n  lcd.setCursor(0, 0);\n  lcd.print("CircuitVerse");\n}\n\nvoid loop() {\n  lcd.setCursor(0, 1);\n  lcd.print(millis() / 1000);\n  delay(500);\n}\n',
		},
		{
			"Ultrasonic",
			"void setup() {\n  pinMode(9, OUTPUT);\n  Serial.begin(9600);\n}\n\nvoid loop() {\n  digitalWrite(9, HIGH);\n  delayMicroseconds(10);\n  digitalWrite(9, LOW);\n  long us = pulseIn(10, HIGH);\n  Serial.println(us * 0.0343 / 2);\n  delay(200);\n}\n",
		},
	},
	pylite = {
		{
			"Blink",
			"import gpio, time\n\ngpio.setup(17, gpio.OUT)\nwhile True:\n    gpio.output(17, 1)\n    time.sleep(0.5)\n    gpio.output(17, 0)\n    time.sleep(0.5)\n",
		},
		{
			"Data logger",
			'import env, fs, time\n\nfs.write("log.csv", "t,temp,humidity\\n")\nfor i in range(10):\n    t = env.temperature()\n    h = env.humidity()\n    fs.append("log.csv", f"{i},{t:.1f},{h:.1f}\\n")\n    print(f"logged {t:.1f} C")\n    time.sleep(0.5)\nprint("done")\n',
		},
		{ "Network telemetry", 'import env, net, time\n\nfor i in range(5):\n    net.send("lab", f"temp={env.temperature():.1f}")\n    time.sleep(0.5)\n' },
		{
			"Button counter",
			'import gpio, time\n\ngpio.setup(27, gpio.PULL_UP)\ncount = 0\nlast = 1\nwhile True:\n    now = gpio.input(27)\n    if now == 0 and last == 1:\n        count += 1\n        print("presses:", count)\n    last = now\n    time.sleep(0.02)\n',
		},
	},
	verilite = {
		{ "Switches → LEDs", "module top(input clk, input [7:0] sw, output [7:0] led);\n  assign led = sw;\nendmodule\n" },
		{
			"Counter",
			"module top(input clk, input [3:0] btn, output reg [7:0] led);\n  always @(posedge clk) begin\n    if (btn[0]) led <= 8'd0;\n    else led <= led + 1;\n  end\nendmodule\n",
		},
		{
			"Hex display",
			"module top(input clk, input [7:0] sw, output [6:0] seg, output [3:0] an);\n  assign an = 4'b0001;\n  ohm_hex7 dec(.d(sw[3:0]), .seg(seg));\nendmodule\n",
		},
		{
			"Testbench",
			'module dut(input clk, output reg [3:0] q);\n  always @(posedge clk) q <= q + 1;\nendmodule\n\nmodule tb;\n  reg clk;\n  wire [3:0] q;\n  dut u(.clk(clk), .q(q));\n  initial begin\n    clk = 0;\n    #100 $display("q = %d", q);\n    $finish;\n  end\n  always #5 clk = ~clk;\nendmodule\n',
		},
	},
	asm = {
		{ "Countdown", "        LDI #5\nloop:   OUT\n        SUB one\n        JZ done\n        JMP loop\ndone:   OUT\n        HLT\none:    .byte 1\n" },
		{ "Add two numbers", "        LDA a\n        ADD b\n        OUT\n        HLT\na:      .byte 12\nb:      .byte 30\n" },
	},
}
