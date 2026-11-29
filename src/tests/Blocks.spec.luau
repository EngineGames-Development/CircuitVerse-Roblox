-- Block programming: blocks compile to CLite that the real parser accepts and that passes the same checks as
-- typed code; the stored block program round-trips; untrusted block data is cleaned.
return function(OW)
	local Blocks = require(OW.Languages.Blocks)
	local CParser = require(OW.Languages.CLiteParser)
	local PyParser = require(OW.Languages.PyLiteParser)
	local Puzzles = require(OW.Content.Puzzles)
	local Model = require(OW.Simulation.CircuitModel)
	local services = game:GetService("ServerScriptService").CircuitVerseServer.Services:Clone()
	local Bench = require(services.BenchService)
	local PS = require(services.PuzzleService)
	PS.Init({ Bench = Bench, PuzzleContent = Puzzles })

	local function block(t, f, body, alt)
		local b = Blocks.Make(t)
		for k, v in pairs(f or {}) do
			b.f[k] = v
		end
		if body then b.body = body end
		if alt then b.alt = alt end
		return b
	end

	local function blink()
		return {
			setup = { block("pinMode", { pin = 13, mode = "OUTPUT" }) },
			loop = {
				block("write", { pin = 13, level = "HIGH" }),
				block("wait", { ms = 500 }),
				block("write", { pin = 13, level = "LOW" }),
				block("wait", { ms = 500 }),
			},
		}
	end

	local function bench()
		return { id = "test", circuit = Model.New(), code = {}, graph = nil, piFiles = nil }
	end

	return {
		["every block type compiles to valid CLite"] = function(t)
			local loop = {}
			for name in pairs(Blocks.Types) do
				local b = Blocks.Make(name)
				if b.body then table.insert(b.body, Blocks.Make("wait")) end
				if b.alt then table.insert(b.alt, Blocks.Make("print")) end
				table.insert(loop, b)
			end
			local code = Blocks.ToCLite({ setup = { Blocks.Make("pinMode") }, loop = loop })
			local _, err = CParser.Parse(code)
			t.ok(err == nil, "parse error: " .. (err and (tostring(err.line) .. ": " .. tostring(err.msg)) or "") .. "\n" .. code)
			t.ok(string.find(code, "Serial.begin(9600);", 1, true) ~= nil, "print blocks start the serial port")
		end,
		["blink blocks solve the Blink! taster"] = function(t)
			local b = bench()
			PS.Load(b, Puzzles.ById.pz_blink)
			b.code.clite = Blocks.ToCLite(blink())
			local ok, results = PS.Evaluate(b, Puzzles.ById.pz_blink)
			t.ok(ok, results[1] and results[1].text or "")
		end,
		["if-pin blocks solve Press to Light"] = function(t)
			local b = bench()
			local p = Puzzles.ById.pz_button_code
			PS.Load(b, p)
			b.code.clite = Blocks.ToCLite({
				setup = { block("pinMode", { pin = 2, mode = "INPUT_PULLUP" }), block("pinMode", { pin = 13, mode = "OUTPUT" }) },
				loop = {
					block(
						"ifPin",
						{ pin = 2, level = "LOW" },
						{ block("write", { pin = 13, level = "HIGH" }) },
						{ block("write", { pin = 13, level = "LOW" }) }
					),
				},
			})
			local ok, results = PS.Evaluate(b, p)
			t.ok(ok, results[1] and results[1].text or "")
		end,
		["if-analog blocks solve Night Watch"] = function(t)
			local b = bench()
			local p = Puzzles.ById.pz_night_watch
			PS.Load(b, p)
			t.ok(not PS.Evaluate(b, p), "the starter must not pass")
			b.code.clite = Blocks.ToCLite({
				setup = { block("pinMode", { pin = 13, mode = "OUTPUT" }) },
				loop = {
					block(
						"ifAnalog",
						{ apin = 0, value = 512 },
						{ block("write", { pin = 13, level = "HIGH" }) },
						{ block("write", { pin = 13, level = "LOW" }) }
					),
				},
			})
			local ok, results = PS.Evaluate(b, p)
			t.ok(ok, results[1] and results[1].text or "")
		end,
		["stored blocks round-trip; hand edits drop them"] = function(t)
			local code = Blocks.ToCLite(blink())
			local back = Blocks.FromCode(code)
			t.ok(back ~= nil, "blocks read back")
			t.eq(Blocks.Count(back), 5, "block count")
			t.eq(Blocks.ToCLite(back), code, "same code again")
			local edited = string.gsub(code, "delay%(500%)", "delay(100)", 1)
			t.ok(Blocks.FromCode(edited) == nil, "edited code is no longer blocks")
			t.ok(Blocks.FromCode("void setup() {}\nvoid loop() {}\n") == nil, "typed code has no blocks")
		end,
		["every Pi block compiles to valid PyLite"] = function(t)
			local loop = {}
			for name in pairs(Blocks.Types) do
				local b = Blocks.Make(name, "pylite")
				if b then
					if b.body then table.insert(b.body, Blocks.Make("wait", "pylite")) end
					if b.alt then table.insert(b.alt, Blocks.Make("print", "pylite")) end
					table.insert(loop, b)
				end
			end
			-- an empty container must still be valid Python (pass)
			table.insert(loop, Blocks.Make("repeat", "pylite"))
			local code = Blocks.ToPyLite({ setup = { Blocks.Make("pinMode", "pylite") }, loop = loop })
			local _, err = PyParser.Parse(code)
			t.ok(err == nil, "parse error: " .. (err and (tostring(err.line) .. ": " .. tostring(err.msg)) or "") .. " :: " .. code)
			t.ok(Blocks.Make("beep", "pylite") == nil and Blocks.Make("ifAnalog", "pylite") == nil, "no beep / analog blocks on the Pi")
		end,
		["Pi blink blocks solve Twice as Fast"] = function(t)
			local b = bench()
			local p = Puzzles.ById.pz_pi_faster
			PS.Load(b, p)
			local prog = {
				setup = { block("pinMode", { pin = 17, mode = "OUT" }) },
				loop = {
					block("write", { pin = 17, level = "HIGH" }),
					block("wait", { ms = 250 }),
					block("write", { pin = 17, level = "LOW" }),
					block("wait", { ms = 250 }),
				},
			}
			local code = Blocks.ToPyLite(prog)
			t.ok(string.find(code, "gpio.output(17, 1)", 1, true) ~= nil and string.find(code, "time.sleep(0.25)", 1, true) ~= nil, code)
			-- the Pi verifies the program it last ran (the terminal sends it as code.pylite)
			b.code.pylite = code
			local ok, results = PS.Evaluate(b, p)
			t.ok(ok, results[1] and results[1].text or "")
			local back = Blocks.FromCode(code, "pylite")
			t.ok(back ~= nil and Blocks.Count(back) == 5, "Pi blocks read back")
			t.eq(
				Blocks.Clean({ setup = { { t = "write", f = { pin = 99 } }, { t = "beep", f = {} } } }, "pylite").setup[1].f.pin,
				27,
				"Pi pins are clamped to GPIO 2-27"
			)
			t.eq(#Blocks.Clean({ setup = { { t = "beep", f = {} } } }, "pylite").setup, 0, "Uno-only blocks are dropped on the Pi")
		end,
		["untrusted block data is cleaned"] = function(t)
			local deep = { t = "repeat", f = { n = 2 }, body = {} }
			local cur = deep
			for _ = 1, 10 do
				local nxt = { t = "repeat", f = { n = 2 }, body = {} }
				table.insert(cur.body, nxt)
				cur = nxt
			end
			local many = {}
			for _ = 1, 200 do
				table.insert(many, { t = "wait", f = { ms = 1 } })
			end
			local prog = Blocks.Clean({
				setup = {
					{ t = "evil", f = {} },
					{ t = "write", f = { pin = 999, level = "MAYBE" } },
					{ t = "print", f = { text = 'hi"); while(1){} //\\' } },
					deep,
				},
				loop = many,
			})
			t.eq(prog.setup[1].t, "write", "unknown block types are dropped")
			t.eq(prog.setup[1].f.pin, 19, "pins are clamped")
			t.eq(prog.setup[1].f.level, "HIGH", "bad options fall back to the default")
			t.ok(
				not string.find(prog.setup[2].f.text, '"', 1, true) and not string.find(prog.setup[2].f.text, "\\", 1, true),
				"no quotes or backslashes in text"
			)
			local depth, node = 1, prog.setup[3]
			while node and node.body and node.body[1] do
				depth += 1
				node = node.body[1]
			end
			t.ok(depth <= Blocks.MaxDepth, "nesting is limited (" .. depth .. ")")
			t.ok(Blocks.Count(prog) <= Blocks.MaxBlocks, "block count is limited")
			local _, err = CParser.Parse(Blocks.ToCLite(prog))
			t.ok(err == nil, "cleaned program still compiles")
		end,
	}
end
