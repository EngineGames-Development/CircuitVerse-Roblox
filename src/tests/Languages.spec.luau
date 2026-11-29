return function(OW)
	local CParser = require(OW.Languages.CLiteParser)
	local PyParser = require(OW.Languages.PyLiteParser)
	local Runtime = require(OW.Languages.Runtime)

	-- Run a program for `seconds` of virtual time and capture Serial/print output.
	local function runC(src, seconds, extra)
		local prog, err = CParser.Parse(src)
		if not prog then return nil, err end
		local out = {}
		local natives = {
			["Serial.begin"] = function()
				return nil
			end,
			["Serial.println"] = function(rt, args, nodes)
				table.insert(out, args[1] ~= nil and rt:ToStr(args[1], nodes[1] and nodes[1].float) or "")
			end,
			["Serial.print"] = function(rt, args, nodes)
				table.insert(out, rt:ToStr(args[1], nodes[1] and nodes[1].float))
			end,
			delay = function(rt, args)
				rt:Sleep(args[1] / 1000)
			end,
			millis = function(rt)
				return math.floor(rt.clock * 1000)
			end,
		}
		for k, v in pairs(extra or {}) do
			natives[k] = v
		end
		local rt = Runtime.new(prog, { natives = natives, constants = { HIGH = 1, LOW = 0 } })
		rt:Start()
		local t = 0
		while t < (seconds or 0.1) do
			rt:Tick(t, 0.005)
			t += 0.005
			if rt.status == "error" or rt.status == "finished" then break end
		end
		return rt, out
	end

	local function runPy(src)
		local prog, err = PyParser.Parse(src)
		if not prog then return nil, err end
		local out = {}
		local natives = {
			print = function(rt, args)
				local parts = {}
				for i, a in ipairs(args) do
					parts[i] = rt:ToStr(a)
				end
				table.insert(out, table.concat(parts, " "))
			end,
			range = function(_rt, args)
				local a, b, s = 0, args[1], 1
				if #args >= 2 then
					a, b = args[1], args[2]
				end
				if #args >= 3 then s = args[3] end
				return { __k = "range", start = a, stop = b, step = s }
			end,
			len = function(_rt, args)
				local v = args[1]
				if typeof(v) == "string" then return #v end
				return v.n or #v.keys
			end,
			str = function(rt, args)
				return rt:ToStr(args[1])
			end,
		}
		local rt = Runtime.new(prog, { natives = natives, modules = { time = {
			sleep = function(rt, a)
				rt:Sleep(a[1])
			end,
		} } })
		rt:Start()
		local t = 0
		while t < 5 and rt.status ~= "finished" and rt.status ~= "error" do
			rt:Tick(t, 0.005)
			t += 0.005
		end
		return rt, out
	end

	return {
		["CLite arithmetic and integer division"] = function(t)
			local rt, out = runC([[
int a = 7;
float f = 7;
void setup() { Serial.println(a / 2); Serial.println(f / 2); Serial.println(a % 3); Serial.println((float)a / 2); }
void loop() {}
]])
			t.ok(rt and rt.status ~= "error", rt and rt.error and rt.error.msg)
			t.eq(out[1], "3", "7/2 int")
			t.eq(out[2], "3.50", "7.0/2 float")
			t.eq(out[3], "1", "7%3")
			t.eq(out[4], "3.50", "cast")
		end,
		["CLite loops, arrays, functions, recursion"] = function(t)
			local rt, out = runC([[
#define N 5
int fib(int n) { if (n < 2) return n; return fib(n - 1) + fib(n - 2); }
int data[N] = {3, 1, 4, 1, 5};
void setup() {
  int sum = 0;
  for (int i = 0; i < N; i++) { sum += data[i]; }
  Serial.println(sum);
  Serial.println(fib(10));
  int k = 0;
  while (true) { k++; if (k > 3) break; }
  Serial.println(k);
  switch (k) { case 4: Serial.println("four"); break; default: Serial.println("other"); }
}
void loop() {}
]])
			t.ok(rt.status ~= "error", rt.error and rt.error.msg)
			t.eq(out[1], "14")
			t.eq(out[2], "55")
			t.eq(out[3], "4")
			t.eq(out[4], "four")
		end,
		["CLite delay advances virtual time"] = function(t)
			local _, out = runC(
				[[
void setup() {}
void loop() { Serial.println(millis()); delay(100); }
]],
				0.35
			)
			t.ok(#out >= 3 and #out <= 5, "expected ~4 prints, got " .. #out)
			t.ok(tonumber(out[2]) >= 100 and tonumber(out[2]) <= 110, "second print at ~100 ms: " .. tostring(out[2]))
		end,
		["CLite runtime error names the line"] = function(t)
			local rt = runC("int a[3];\nvoid setup() {\n  a[5] = 1;\n}\nvoid loop() {}\n")
			t.eq(rt.status, "error")
			t.eq(rt.error.line, 3, "line")
		end,
		["CLite parse error"] = function(t)
			local rt, err = runC("void setup() { int x = ; }\nvoid loop(){}")
			t.ok(rt == nil and err and err.line == 1, "parse error reported")
		end,
		["CLite infinite loop is throttled, not frozen"] = function(t)
			local rt = runC("void setup() { while (true) { } }\nvoid loop() {}", 0.05)
			t.eq(rt.status, "running")
		end,
		["CLite structs"] = function(t)
			local rt, out = runC([[
struct Point { int x; int y; };
void setup() { Point p; p.x = 3; p.y = 4; Point q = p; q.x = 10; Serial.println(p.x + p.y); Serial.println(q.x); }
void loop() {}
]])
			t.ok(rt.status ~= "error", rt.error and rt.error.msg)
			t.eq(out[1], "7")
			t.eq(out[2], "10", "copy semantics")
		end,
		["PyLite basics"] = function(t)
			local rt, out = runPy([[
import time
def square(x):
    return x * x
total = 0
for i in range(5):
    total += square(i)
print(total)
data = [1, 2, 3]
data.append(4)
print(len(data), data[-1])
d = {"a": 1}
d["b"] = 2
print(d["b"] + d.get("c", 10))
name = "volta"
print(f"hi {name.upper()} {3.14159:.2f}")
try:
    x = 1 / 0
except ZeroDivisionError as e:
    print("caught")
print(5 // 2, 7 % 3, 2 ** 3)
print(1 < 2 < 3, "a" in "cat")
]])
			t.ok(rt and rt.status == "finished", rt and rt.error and rt.error.msg or "did not finish")
			t.eq(out[1], "30")
			t.eq(out[2], "4 4")
			t.eq(out[3], "12")
			t.eq(out[4], "hi VOLTA 3.14")
			t.eq(out[5], "caught")
			t.eq(out[6], "2 1 8")
			t.eq(out[7], "True True")
		end,
		["PyLite indentation error"] = function(t)
			local rt, err = runPy("if True:\n    x = 1\n  y = 2\n")
			t.ok(rt == nil and err ~= nil, "indent error")
		end,
	}
end
