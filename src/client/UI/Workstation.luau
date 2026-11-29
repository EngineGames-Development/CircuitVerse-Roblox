-- CircuitVerse Workstation window: one window per open bench, with tabs appropriate to the bench kind
-- and a mission strip to submit work for server-side verification.
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Missions = require(OW.Content.Missions)
local Templates = require(OW.Content.CodeTemplates)
local Net = require(OW.Net.Net)
local VL = require(OW.Languages.VeriLite)
local HdlLib = require(OW.Languages.HdlLibrary)
local Asm = require(OW.Languages.Ohm8Assembler)
local CParser = require(OW.Languages.CLiteParser)
local PyParser = require(OW.Languages.PyLiteParser)
local Shell = require(OW.Simulation.PiShell)
local FS = require(OW.Simulation.VirtualFS)
local Kit = require(script.Parent.Kit)
local CircuitEditor = require(script.Parent.CircuitEditor)
local IDE = require(script.Parent.CodeIDE)
local LogicEditor = require(script.Parent.LogicEditor)
local PcbEditor = require(script.Parent.PcbEditor)
local SolderStation = require(script.Parent.SolderStation)
local QuickStart = require(script.Parent.QuickStart)
local PuzzlePanel = require(script.Parent.PuzzlePanel)
local BlocksEditor = require(script.Parent.BlocksEditor)
local State = require(script.Parent.Parent.Controllers.State)
local T = Kit.Theme
local New = Kit.New

local WS = {}

local TITLES = {
	breadboard = "Breadboard Station",
	embedded = "Embedded Station",
	pi = "Volta Pi Terminal",
	fpga = "FPGA Workstation",
	logic = "Logic Designer",
	cpu = "OHM-8 CPU Console",
	pcb = "PCB Design Terminal",
	solder = "Soldering Station",
}

local function debounce(delay, fn)
	local token = 0
	return function(...)
		token += 1
		local my = token
		local args = table.pack(...)
		task.delay(delay, function()
			if my == token then fn(table.unpack(args, 1, args.n)) end
		end)
	end
end

----------------------------------------------------------------- mission strip
local function missionStrip(parent, s, screen)
	local strip = Kit.Panel({
		Name = "MissionStrip",
		Size = UDim2.new(1, 0, 0, 40),
		Position = UDim2.fromScale(0, 1),
		AnchorPoint = Vector2.new(0, 1),
		Parent = parent,
		Color = T.Panel2,
	})
	local list = {}
	for _, m in ipairs(Missions.List) do
		if m.station == s.kind or (s.kind == "embedded" and m.station == "breadboard") then table.insert(list, m) end
	end
	local idx = 1
	local profile = State.Profile
	-- jump to the first unfinished mission
	for i, m in ipairs(list) do
		if not (profile and profile.missions and profile.missions[m.id]) then
			idx = i
			break
		end
	end
	local title = Kit.Label({
		Text = "",
		Font = T.FontBold,
		TextSize = 13,
		Size = UDim2.new(1, -420, 1, 0),
		Position = UDim2.fromOffset(80, 0),
		Parent = strip,
		Truncate = true,
	})
	local function show()
		local m = list[idx]
		if not m then
			title.Text = "No missions for this station: free building!"
			return
		end
		local done = State.Profile and State.Profile.missions and State.Profile.missions[m.id]
		title.Text = (done and "✓ " or "") .. "T" .. m.tier .. " · " .. m.title .. "  —  " .. m.brief
	end
	Kit.Button({
		Text = "◀",
		Size = UDim2.fromOffset(32, 30),
		Position = UDim2.fromOffset(6, 5),
		Style = "ghost",
		Parent = strip,
		OnClick = function()
			idx = math.max(1, idx - 1)
			show()
		end,
	})
	Kit.Button({
		Text = "▶",
		Size = UDim2.fromOffset(32, 30),
		Position = UDim2.fromOffset(42, 5),
		Style = "ghost",
		Parent = strip,
		OnClick = function()
			idx = math.min(#list, idx + 1)
			show()
		end,
	})
	Kit.Button({
		Text = "Brief",
		Size = UDim2.fromOffset(70, 30),
		Position = UDim2.new(1, -330, 0, 5),
		Style = "ghost",
		Parent = strip,
		OnClick = function()
			local m = list[idx]
			if not m then return end
			local w = Kit.Window(screen, m.title, UDim2.fromOffset(560, 420))
			local sc = Kit.Scroll({ Parent = w.body, Gap = 8 })
			Kit.Label({ Text = m.brief, Wrap = true, AutoY = true, Size = UDim2.new(1, -10, 0, 0), Parent = sc, Order = 1 })
			for i, st in ipairs(m.steps or {}) do
				Kit.Label({ Text = i .. ". " .. st, Wrap = true, AutoY = true, Size = UDim2.new(1, -10, 0, 0), Color = T.Subtext, Parent = sc, Order = 1 + i })
			end
			for i, h in ipairs(m.hints or {}) do
				Kit.Label({ Text = "💡 " .. h, Wrap = true, AutoY = true, Size = UDim2.new(1, -10, 0, 0), Color = T.Accent2, Parent = sc, Order = 20 + i })
			end
			Kit.Label({ Text = string.format("Reward: %d XP · ◆ %d", m.xp, m.coins), Color = Color3.fromRGB(253, 224, 71), Parent = sc, Order = 40 })
			if m.starter and s.setCode then
				Kit.Button({
					Text = "Load starter code",
					Style = "cyan",
					Size = UDim2.fromOffset(160, 32),
					Parent = sc,
					Order = 41,
					OnClick = function()
						s.setCode(m.starter.lang, m.starter.code)
						w.close()
					end,
				})
			end
		end,
	})
	local resultBox = nil
	Kit.Button({
		Text = "Submit for review",
		Size = UDim2.fromOffset(150, 30),
		Position = UDim2.new(1, -254, 0, 5),
		Style = "primary",
		Parent = strip,
		OnClick = function()
			local m = list[idx]
			if not m then return end
			if s.flush then s.flush() end
			title.Text = "Simulating your design on the review server…"
			local ok, res = Net.Request("Mission.Submit", { mission = m.id, bench = s.id })
			show()
			if not ok then
				State.Toast("error", "Submission failed", res)
				return
			end
			if resultBox then resultBox.close() end
			Kit.Sound(res.passed and "success" or "error")
			resultBox = Kit.Window(screen, (res.passed and "✓ Passed: " or "✗ Not yet: ") .. m.title, UDim2.fromOffset(520, 320))
			local sc = Kit.Scroll({ Parent = resultBox.body, Gap = 6 })
			for i, r in ipairs(res.results) do
				Kit.Label({
					Text = (r.ok and "✓ " or "✗ ") .. r.text,
					Wrap = true,
					AutoY = true,
					Size = UDim2.new(1, -10, 0, 0),
					Color = r.ok and T.Good or T.Bad,
					Order = i,
					Parent = sc,
				})
			end
			if res.reward then
				Kit.Label({
					Text = string.format("+%d XP  ·  ◆ +%d", res.reward.xp, res.reward.coins),
					Font = T.FontBold,
					Color = Color3.fromRGB(253, 224, 71),
					Order = 99,
					Parent = sc,
				})
			elseif res.heldTier then
				Kit.Label({
					Text = string.format("🔒 Reward unlocks at Tier %d. Submit this again once you get there to claim it.", res.heldTier),
					Wrap = true,
					AutoY = true,
					Size = UDim2.new(1, -10, 0, 0),
					Color = Color3.fromRGB(253, 224, 71),
					Order = 99,
					Parent = sc,
				})
			elseif res.repeatRun then
				Kit.Label({ Text = "Already completed: no new reward, but great practice!", Color = T.Subtext, Order = 99, Parent = sc })
			end
		end,
	})
	Kit.Button({
		Text = "Contracts",
		Size = UDim2.fromOffset(92, 30),
		Position = UDim2.new(1, -98, 0, 5),
		Style = "ghost",
		Parent = strip,
		OnClick = function()
			local ok, contracts = Net.Request("Contracts.List")
			if not ok then return end
			list = {}
			for _, c in ipairs(contracts) do
				if c.station == s.kind or (s.kind == "embedded" and c.station == "breadboard") then table.insert(list, c) end
			end
			if #list == 0 then State.Toast("info", "No contracts for this station today", "Try another lab, or check back tomorrow.") end
			idx = 1
			show()
		end,
	})
	show()
	return strip
end

----------------------------------------------------------------- embedded / Pi code tabs
local function codeTab(parent, s, lang)
	local runner = s.runner
	local ide
	local pushCode = debounce(1.2, function(text)
		s.op({ k = "code", lang = lang, text = text }, true)
	end)
	local function errorsFor(src)
		local _, err
		if lang == "clite" then
			_, err = CParser.Parse(src)
		else
			_, err = PyParser.Parse(src)
		end
		return err
	end
	ide = IDE.new(parent, {
		lang = lang,
		title = lang == "clite" and "CLite · Arduino-style" or "PyLite",
		source = (s.state.code and s.state.code[lang] ~= "" and s.state.code[lang]) or Templates[lang][1][2],
		templates = Templates[lang],
		docs = IDE.Docs[lang],
		onChange = function(t)
			pushCode(t)
			ide:SetError(nil)
		end,
		onCompile = function()
			local err = errorsFor(ide:GetText())
			if err then
				ide:SetError(err)
			else
				ide:SetError(nil)
				ide:Status("✓ Compiles cleanly", T.Good)
			end
		end,
		onRun = function()
			local ok, errs = runner:LoadProgram(lang, ide:GetText())
			if not ok then
				ide:SetError(errs[1])
				return
			end
			ide:SetError(nil)
			if runner.rt then runner.rt:SetBreakpoints(ide.breakpoints) end
			runner.serialOut = {}
			runner:StartProgram()
			ide:ClearConsole()
			ide:Status("▶ Running on " .. (runner.boardDef and runner.boardDef.name or "board"), T.Good)
			task.spawn(Net.Request, "Bench.Op", { bench = s.id, quiet = true, op = { k = "code", lang = lang, text = ide:GetText() } })
		end,
		onStop = function()
			runner:StopProgram()
			ide:Status("■ Stopped")
			ide:SetPaused(nil)
		end,
		onStep = function()
			if runner.rt then
				runner.rt:EnableDebug(true)
				if runner.rt.status == "paused" then
					runner.rt:Continue(true)
				else
					runner.rt.stepMode = true
				end
			end
		end,
		onContinue = function()
			if runner.rt and runner.rt.status == "paused" then
				runner.rt.stepMode = false
				runner.rt:SetBreakpoints(ide.breakpoints)
				runner.rt:Continue(false)
				ide:SetPaused(nil)
			end
		end,
		onBreakpoints = function(bp)
			if runner.rt then runner.rt:SetBreakpoints(bp) end
		end,
		onConsoleInput = function(text)
			table.insert(runner.serialIn, text)
			ide:Print("<font color='#67E8F9'>&gt; " .. IDE.Escape(text) .. "</font>")
		end,
	})
	s.setCode = function(l, code)
		if l == lang then
			ide:SetText(code)
			s.op({ k = "code", lang = lang, text = code }, true)
		end
	end
	s.flush = function()
		s.op({ k = "code", lang = lang, text = ide:GetText() }, true)
	end
	-- the Blocks tab uploads through the same path as the Run button
	s.runCode = function()
		ide.opts.onRun()
	end
	-- code from the server (a collaborator, a puzzle loading or resetting its starter code): our own edits are
	-- sent quietly and never echo back, so whatever arrives here replaces the editor's text
	local codeConn = s.Changed:Connect(function(what)
		if what ~= "code" and what ~= "full" then return end
		local remote = s.state.code and s.state.code[lang]
		if typeof(remote) == "string" and remote ~= "" and remote ~= ide:GetText() then ide:SetText(remote) end
	end)
	local lastCount = 0
	local conn = s.Updated:Connect(function()
		local rt = runner.rt
		if #runner.serialOut ~= lastCount or runner.serialDirty then
			runner.serialDirty = false
			lastCount = #runner.serialOut
			local lines = {}
			for i = math.max(1, #runner.serialOut - 150), #runner.serialOut do
				lines[#lines + 1] = IDE.Escape(runner.serialOut[i].text)
			end
			ide:SetConsole(lines)
		end
		if rt then
			if rt.status == "error" and rt.error and ide.errorLine ~= rt.error.line then
				ide:SetError(rt.error)
				ide:Status("✖ Runtime error", T.Bad)
			elseif rt.status == "paused" and ide.pausedLine ~= rt.pausedLine then
				ide:SetPaused(rt.pausedLine, rt:Snapshot())
				ide:Status("⏸ Paused at line " .. tostring(rt.pausedLine), T.Warn)
			elseif rt.status == "finished" and ide.statusLabel.Text ~= "Program finished" then
				ide:Status("Program finished", T.Subtext)
			end
		end
	end)
	return ide, {
		Disconnect = function()
			conn:Disconnect()
			codeConn:Disconnect()
		end,
	}
end

-- Pi: terminal + file editor
local function piTabs(body, s, tabsDef)
	local runner = s.runner
	local fs = runner.fs
	local shell = Shell.new(fs, runner)
	local syncFs = debounce(1.0, function()
		s.op({ k = "pifs", data = fs:Serialize() }, true)
	end)
	local term = New("Frame", { Name = "Terminal", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = body })
	local termIde
	local foreground = nil
	termIde = IDE.new(term, {
		lang = "pylite",
		title = "volta@volta-pi",
		consoleTitle = "TERMINAL · simulated VoltaOS (not a real Linux)",
		source = "",
		inputPlaceholder = "type a command, e.g. ls, cat README.txt, python blink.py",
		extraButtons = {
			{
				"Ctrl+C",
				function()
					if foreground then
						runner:StopProgram()
						termIde:Print("^C")
						foreground = nil
					end
				end,
				"danger",
			},
		},
		onConsoleInput = function(line)
			if foreground and runner.rt and runner.rt.status ~= "finished" and runner.rt.status ~= "error" then
				table.insert(runner.serialIn, line) -- program input()
				termIde:Print(IDE.Escape(line))
				return
			end
			termIde:Print("<font color='#86EFAC'>" .. IDE.Escape(shell:Prompt()) .. "</font>" .. IDE.Escape(line))
			local res = shell:Exec(line)
			if res.clear then termIde:ClearConsole() end
			for _, l in ipairs(res.lines) do
				termIde:Print(IDE.Escape(l))
			end
			if res.run then
				local ok, errs = runner:LoadProgram("pylite", res.run.source)
				if not ok then
					termIde:Print(string.format("<font color='#F87171'>  File \"%s\", line %d\n%s</font>", res.run.path, errs[1].line, IDE.Escape(errs[1].msg)))
					shell.procs[res.run.pid] = nil
				else
					runner.serialOut = {}
					runner:StartProgram()
					foreground = res.run.pid
					-- missions and puzzles verify the program the Pi last ran
					s.op({ k = "code", lang = "pylite", text = res.run.source }, true)
				end
			end
			if res.kill and foreground == res.kill then
				runner:StopProgram()
				foreground = nil
			end
			if res.edit then s.openFile(res.edit) end
			syncFs()
		end,
	})
	-- hide the code area: terminal is console-only
	term.IDE.Editor.Visible = false
	term.IDE.Console.Size = UDim2.new(1, 0, 1, -42)
	term.IDE.Console.Position = UDim2.fromOffset(0, 42)
	termIde:Print("VoltaOS 1.0 (simulated) on Volta Pi. Type 'help'.")
	local seen = 0
	local conn = s.Updated:Connect(function()
		if foreground then
			for i = seen + 1, #runner.serialOut do
				termIde:Print(IDE.Escape(runner.serialOut[i].text))
			end
			seen = #runner.serialOut
			local st, err = runner:ProgramStatus()
			if st == "error" then
				termIde:Print("<font color='#F87171'>Traceback: line " .. tostring(err.line) .. ": " .. IDE.Escape(tostring(err.msg)) .. "</font>")
				shell.procs[foreground] = nil
				foreground = nil
				syncFs()
			elseif st == "finished" then
				shell.procs[foreground] = nil
				foreground = nil
				syncFs()
			end
		else
			seen = 0
		end
	end)
	-- editor tab
	local editorFrame = New("Frame", { Name = "Files", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = body })
	local current = "/home/volta/blink.py"
	local fileIde
	fileIde = IDE.new(editorFrame, {
		lang = "pylite",
		title = current,
		source = select(2, fs:Read(current)) or "",
		templates = Templates.pylite,
		docs = IDE.Docs.pylite,
		onChange = function(t)
			fs:Write(current, t, false)
			syncFs()
		end,
		onCompile = function()
			local _, err = PyParser.Parse(fileIde:GetText())
			if err then
				fileIde:SetError(err)
			else
				fileIde:SetError(nil)
				fileIde:Status("✓ OK", T.Good)
			end
		end,
		onRun = function()
			editorFrame.Visible = false
			term.Visible = true
			if tabsDef.setActive then tabsDef.setActive("terminal") end
			termIde.opts.onConsoleInput("python " .. current)
		end,
	})
	s.openFile = function(path)
		current = path
		local ok, data = fs:Read(path)
		fileIde:SetText(ok and data or "")
		editorFrame.IDE:FindFirstChild("Title", true)
		term.Visible = false
		editorFrame.Visible = true
		if tabsDef.setActive then tabsDef.setActive("files") end
	end
	s.flush = function()
		s.op({ k = "pifs", data = fs:Serialize() }, true)
	end
	-- files from the server (a puzzle loading or resetting): replace the file system in place, so the shell and
	-- the editor keep working on the same object, and reload the open file
	local fsConn = s.Changed:Connect(function(what)
		if (what ~= "pifs" and what ~= "full") or typeof(s.state.piFiles) ~= "table" then return end
		local fresh = FS.Deserialize(s.state.piFiles)
		fs.root, fs.cwd = fresh.root, fresh.cwd
		local okRead, data = fs:Read(current)
		if okRead and data ~= fileIde:GetText() then fileIde:SetText(data) end
	end)
	local pending = conn
	conn = {
		Disconnect = function()
			pending:Disconnect()
			fsConn:Disconnect()
		end,
	}
	s.setCode = function(_lang, code)
		fs:Write("/home/volta/main.py", code, false)
		s.openFile("/home/volta/main.py")
	end
	-- the Blocks tab keeps its program in blocks.py and runs it from the terminal like a typed command
	local BLOCKS_FILE = "/home/volta/blocks.py"
	s.piBlocks = {
		target = "pylite",
		runNote = "Running blocks.py on the Pi (python blocks.py). Watch the Terminal and Circuit tabs.",
		read = function()
			local okRead, data = fs:Read(BLOCKS_FILE)
			return okRead and data or ""
		end,
		write = function(text, now)
			fs:Write(BLOCKS_FILE, text, false)
			if current == BLOCKS_FILE then fileIde:SetText(text) end
			if now then
				s.op({ k = "pifs", data = fs:Serialize() }, true)
			else
				syncFs()
			end
		end,
		run = function()
			termIde.opts.onConsoleInput("python blocks.py")
		end,
	}
	return { terminal = term, files = editorFrame }, conn
end

----------------------------------------------------------------- FPGA tabs
local function fpgaTabs(body, s)
	local runner = s.runner
	local frames = {}
	local hdl = New("Frame", { Name = "HDL", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = body })
	frames.hdl = hdl
	local report = nil
	local sim
	local ide
	local push = debounce(1.2, function(t)
		s.op({ k = "code", lang = "verilite", text = t }, true)
	end)
	local function compile()
		local src = ide:GetText()
		local full = HdlLib.ResolveFor(src) .. "\n" .. src
		local libLines = select(2, string.gsub(HdlLib.ResolveFor(src), "\n", "")) + 1
		local parsed, perr = VL.Parse(full)
		if not parsed then
			perr.line = math.max(1, perr.line - libLines)
			ide:SetError(perr)
			return nil
		end
		local d, eerr = VL.Elaborate(parsed)
		if not d then
			if eerr.line and eerr.line > libLines then
				eerr.line -= libLines
			end
			ide:SetError(eerr)
			return nil
		end
		ide:SetError(nil)
		report = d:Synthesize()
		ide:ClearConsole()
		ide:Print("<font color='#C4B5FD'>CircuitVerse simulated synthesis</font> (estimates, not a real toolchain)")
		ide:Print(string.format("Top: %s   instances: %d   signals: %d", d.top, report.instances, report.signals))
		ide:Print(
			string.format(
				"LUTs ≈ %d (%.1f%% of 1280)   FFs: %d   memory bits: %d   muxes: %d",
				report.luts,
				report.utilisation,
				report.flipFlops,
				report.memoryBits,
				report.muxes
			)
		)
		ide:Print(string.format("logic depth ≈ %d   fmax ≈ %d MHz", report.logicDepth, report.fmaxMHz))
		for _, w in ipairs(d.warnings) do
			ide:Print("<font color='#FBBF24'>warning: " .. IDE.Escape(w) .. "</font>")
		end
		ide:Print("<font color='#67E8F9'>RTL netlist</font>")
		for i, n in ipairs(d:Netlist()) do
			if i > 24 then
				ide:Print("…")
				break
			end
			ide:Print(
				string.format("  %-14s %-8s ← %s", n.signal, n.kind == "register" and ("reg@" .. (n.clock or "")) or "comb", table.concat(n.from, ", "))
			)
		end
		return d
	end
	ide = IDE.new(hdl, {
		lang = "verilite",
		title = "VeriLite HDL",
		consoleTitle = "SYNTHESIS · SIMULATION LOG",
		source = (s.state.code and s.state.code.verilite ~= "" and s.state.code.verilite) or Templates.verilite[2][2],
		templates = Templates.verilite,
		docs = {
			{ "Board ports (top module)", "clk, sw[7:0], btn[3:0] in · led[7:0], seg[6:0], an[3:0] out · io_in[15:0], io_out[15:0], io_oe[15:0]" },
			{ "always @(posedge clk)", "Registers update on the board clock with <= (non-blocking)." },
			{ "assign y = a & b;", "Continuous (combinational) logic." },
			{
				"Library",
				"ohm_mux2, ohm_dff, ohm_reg, ohm_counter, ohm_adder, ohm_decoder2, ohm_ram, ohm_clkdiv, ohm_debounce, ohm_hex7, ohm8_alu, ohm8_pc, ohm8_cpu",
			},
			{ "Testbench", "A module with no ports + initial begin … #10 … $display(...); $finish; end. Press Simulate." },
			{ "Not supported", "signed arithmetic, x/z values, >32-bit signals, tasks/functions, generate." },
		},
		onChange = function(t)
			push(t)
		end,
		onCompile = function()
			compile()
		end,
		onRun = function()
			local ok, _errs, _rep = runner:LoadProgram("verilite", ide:GetText())
			if not ok then
				compile()
				return
			end
			compile()
			runner:StartProgram()
			ide:Status("▶ Programmed the FPGA. See the Board tab", T.Good)
			task.spawn(Net.Request, "Bench.Op", { bench = s.id, op = { k = "code", lang = "verilite", text = ide:GetText() } })
		end,
		onStop = function()
			runner:StopProgram()
			ide:Status("■ Fabric stopped")
		end,
		extraButtons = {
			{
				"∿ Simulate",
				function()
					local d = compile()
					if not d then return end
					sim = VL.NewSim(d)
					local watch = {}
					for _, name in ipairs(d.sigOrder) do
						if not d.signals[name].mem and #watch < 10 then table.insert(watch, name) end
					end
					sim:Watch(watch)
					if #d.ports == 0 then
						local ok, err = sim:Advance(2000)
						if not ok then ide:Print("<font color='#F87171'>" .. IDE.Escape(tostring(err.msg)) .. "</font>") end
					else
						-- no testbench: drive the clock for 40 cycles with inputs at 0
						if d.signals.clk then
							sim:Clock("clk", 40)
						else
							sim:Advance(40)
						end
					end
					for _, l in ipairs(sim.display) do
						ide:Print(IDE.Escape(l))
					end
					s.wave = {
						names = watch,
						rows = sim.wave,
						widths = (function()
							local w = {}
							for i, n in ipairs(watch) do
								w[i] = d.signals[n].w
							end
							return w
						end)(),
					}
					if s.showWave then s.showWave() end
					ide:Status("Simulated " .. sim.time .. " time units. Open the Waveform tab", T.Accent2)
				end,
				"cyan",
			},
		},
	})
	s.setCode = function(lang, code)
		if lang == "verilite" then ide:SetText(code) end
	end
	local hdlConn = s.Changed:Connect(function(what)
		if what ~= "code" and what ~= "full" then return end
		local remote = s.state.code and s.state.code.verilite
		if typeof(remote) == "string" and remote ~= "" and remote ~= ide:GetText() then ide:SetText(remote) end
	end)
	s.flush = function()
		s.op({ k = "code", lang = "verilite", text = ide:GetText() }, true)
	end
	-- board tab
	local boardF = New("Frame", { Name = "Board", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = body })
	frames.board = boardF
	local pcb = Kit.Panel({ Size = UDim2.fromOffset(760, 420), Position = UDim2.fromScale(0.5, 0.48), Parent = boardF, Color = Color3.fromRGB(70, 24, 110) })
	Kit.Label({
		Text = "VOLTA FPGA-1  ·  1280 LUT fabric (simulated)",
		Font = T.FontBold,
		TextSize = 14,
		Size = UDim2.new(1, -20, 0, 26),
		Position = UDim2.fromOffset(16, 8),
		Parent = pcb,
	})
	New("Frame", { Size = UDim2.fromOffset(120, 120), Position = UDim2.fromOffset(320, 60), BackgroundColor3 = Color3.fromRGB(24, 24, 28), Parent = pcb }, {
		Kit.Corner(4),
		Kit.Label({
			Text = "CV-FPGA\nXC-1280",
			Font = T.Mono,
			TextSize = 13,
			AlignX = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1),
			Color = Color3.fromRGB(180, 180, 190),
		}),
	})
	local leds, switches, buttons, segs = {}, {}, {}, {}
	for i = 0, 7 do
		local x = 40 + (7 - i) * 52
		leds[i] = New(
			"Frame",
			{ Size = UDim2.fromOffset(22, 14), Position = UDim2.fromOffset(x, 210), BackgroundColor3 = Color3.fromRGB(60, 20, 20), Parent = pcb },
			{ Kit.Corner(4) }
		)
		Kit.Label({ Text = "LD" .. i, TextSize = 10, Color = T.Subtext, Size = UDim2.fromOffset(30, 12), Position = UDim2.fromOffset(x - 2, 228), Parent = pcb })
		local sw =
			Kit.Button({ Text = "0", Size = UDim2.fromOffset(28, 44), Position = UDim2.fromOffset(x - 3, 260), Style = "ghost", Parent = pcb, TextSize = 13 })
		Kit.Label({ Text = "SW" .. i, TextSize = 10, Color = T.Subtext, Size = UDim2.fromOffset(30, 12), Position = UDim2.fromOffset(x - 2, 308), Parent = pcb })
		sw.Activated:Connect(function()
			runner.fpgaIO.sw = bit32.bxor(runner.fpgaIO.sw, bit32.lshift(1, i))
			sw.Text = bit32.extract(runner.fpgaIO.sw, i, 1) == 1 and "1" or "0"
			sw.BackgroundColor3 = sw.Text == "1" and T.Accent or T.Panel2
		end)
		switches[i] = sw
	end
	for i = 0, 3 do
		local b = Kit.Button({
			Text = "BTN" .. i,
			Size = UDim2.fromOffset(60, 40),
			Position = UDim2.fromOffset(500 + i * 64, 340),
			Style = "ghost",
			Parent = pcb,
			TextSize = 12,
		})
		Kit.Hold(b, function()
			runner.fpgaIO.btn = bit32.bor(runner.fpgaIO.btn, bit32.lshift(1, i))
			b.BackgroundColor3 = T.Accent
		end, function()
			runner.fpgaIO.btn = bit32.band(runner.fpgaIO.btn, bit32.bnot(bit32.lshift(1, i)))
			b.BackgroundColor3 = T.Panel2
		end)
		buttons[i] = b
	end
	-- 7-segment digit
	local segFrame = New(
		"Frame",
		{ Size = UDim2.fromOffset(90, 140), Position = UDim2.fromOffset(560, 60), BackgroundColor3 = Color3.fromRGB(10, 10, 12), Parent = pcb },
		{ Kit.Corner(6) }
	)
	local segGeo =
		{ { 20, 10, 50, 10 }, { 70, 20, 10, 50 }, { 70, 80, 10, 50 }, { 20, 128, 50, 10 }, { 10, 80, 10, 50 }, { 10, 20, 10, 50 }, { 20, 69, 50, 10 } }
	for i, g in ipairs(segGeo) do
		segs[i - 1] = New("Frame", {
			Size = UDim2.fromOffset(g[3], g[4]),
			Position = UDim2.fromOffset(g[1], g[2] - 6),
			BackgroundColor3 = Color3.fromRGB(50, 12, 12),
			Parent = segFrame,
		}, { Kit.Corner(3) })
	end
	local clockLabel =
		Kit.Label({ Text = "", TextSize = 12, Color = T.Subtext, Size = UDim2.fromOffset(240, 20), Position = UDim2.fromOffset(16, 40), Parent = pcb })
	local rates = { 1, 2, 5, 10, 100, 1000 }
	Kit.Button({
		Text = "Clock rate",
		Size = UDim2.fromOffset(100, 30),
		Position = UDim2.fromOffset(16, 64),
		Style = "ghost",
		Parent = pcb,
		TextSize = 12,
		OnClick = function()
			runner.fpgaIO.clockHz = rates[(table.find(rates, runner.fpgaIO.clockHz) or 6) % #rates + 1]
		end,
	})
	runner.fpgaIO.clockHz = 5
	local fpgaStatus = Kit.Label({
		Text = "",
		TextSize = 12,
		Color = T.Subtext,
		Wrap = true,
		Size = UDim2.fromOffset(280, 60),
		Position = UDim2.fromOffset(16, 100),
		Parent = pcb,
	})
	-- waveform tab
	local waveF = New("Frame", { Name = "Wave", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = body })
	frames.wave = waveF
	local wavePanel =
		Kit.Panel({ Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0.5, 0.5), Parent = waveF, Color = Color3.fromRGB(10, 11, 16), Clip = true })
	s.showWave = function()
		for _, c in ipairs(wavePanel:GetChildren()) do
			if c:IsA("GuiObject") then c:Destroy() end
		end
		local w = s.wave
		if not w or #w.rows == 0 then
			Kit.Label({
				Text = "Press ∿ Simulate in the HDL tab to record waveforms.",
				Color = T.Subtext,
				AlignX = Enum.TextXAlignment.Center,
				Size = UDim2.fromScale(1, 1),
				Parent = wavePanel,
			})
			return
		end
		local rows = w.rows
		local n = math.min(#rows, 120)
		local start = #rows - n + 1
		local width = wavePanel.AbsoluteSize.X - 170
		local colW = width / n
		Kit.Label({
			Text = string.format("t = %d … %d", rows[start].t, rows[#rows].t),
			TextSize = 11,
			Font = T.Mono,
			Color = T.Subtext,
			Size = UDim2.fromOffset(200, 16),
			Position = UDim2.fromOffset(160, 4),
			Parent = wavePanel,
		})
		for si, name in ipairs(w.names) do
			local y = 24 + (si - 1) * 38
			Kit.Label({
				Text = name,
				Font = T.Mono,
				TextSize = 12,
				Size = UDim2.fromOffset(150, 30),
				Position = UDim2.fromOffset(8, y),
				Parent = wavePanel,
				Truncate = true,
			})
			local width1 = w.widths[si] == 1
			local last = nil
			for k = 0, n - 1 do
				local v = rows[start + k][si]
				local x = 160 + k * colW
				if width1 then
					New("Frame", {
						Size = UDim2.fromOffset(math.ceil(colW), 2),
						Position = UDim2.fromOffset(x, v ~= 0 and y + 4 or y + 26),
						BackgroundColor3 = Color3.fromRGB(74, 222, 128),
						BorderSizePixel = 0,
						Parent = wavePanel,
					})
					if last ~= nil and last ~= v then
						New("Frame", {
							Size = UDim2.fromOffset(2, 24),
							Position = UDim2.fromOffset(x, y + 4),
							BackgroundColor3 = Color3.fromRGB(74, 222, 128),
							BorderSizePixel = 0,
							Parent = wavePanel,
						})
					end
				else
					if last ~= v then
						New("Frame", {
							Size = UDim2.fromOffset(2, 24),
							Position = UDim2.fromOffset(x, y + 4),
							BackgroundColor3 = Color3.fromRGB(34, 211, 238),
							BorderSizePixel = 0,
							Parent = wavePanel,
						})
						if colW * 6 > 20 or k % 4 == 0 then
							Kit.Label({
								Text = string.format("%X", v),
								Font = T.Mono,
								TextSize = 11,
								Color = Color3.fromRGB(165, 243, 252),
								Size = UDim2.fromOffset(40, 24),
								Position = UDim2.fromOffset(x + 4, y + 4),
								Parent = wavePanel,
							})
						end
					end
					New("Frame", {
						Size = UDim2.fromOffset(math.ceil(colW), 1),
						Position = UDim2.fromOffset(x, y + 4),
						BackgroundColor3 = Color3.fromRGB(34, 211, 238),
						BorderSizePixel = 0,
						Parent = wavePanel,
					})
					New("Frame", {
						Size = UDim2.fromOffset(math.ceil(colW), 1),
						Position = UDim2.fromOffset(x, y + 27),
						BackgroundColor3 = Color3.fromRGB(34, 211, 238),
						BorderSizePixel = 0,
						Parent = wavePanel,
					})
				end
				last = v
			end
		end
	end
	local conn = s.Updated:Connect(function()
		local io = runner.fpgaIO
		for i = 0, 7 do
			leds[i].BackgroundColor3 = bit32.extract(io.led, i, 1) == 1 and Color3.fromRGB(255, 70, 70) or Color3.fromRGB(60, 20, 20)
		end
		for i = 0, 6 do
			segs[i].BackgroundColor3 = bit32.extract(io.seg, i, 1) == 1 and Color3.fromRGB(255, 60, 60) or Color3.fromRGB(50, 12, 12)
		end
		clockLabel.Text = "Board clock: " .. io.clockHz .. " Hz (slowed so you can watch)"
		local st, err = runner:ProgramStatus()
		fpgaStatus.Text = st == "running" and "● Design running"
			or (st == "error" and ("✖ " .. tostring(err and err.msg)) or "Program the board from the HDL tab")
	end)
	return frames, {
		Disconnect = function()
			conn:Disconnect()
			hdlConn:Disconnect()
		end,
	}
end

----------------------------------------------------------------- CPU console
local function cpuTab(body, s)
	local frame = New("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = body })
	local left = New("Frame", { Size = UDim2.new(1, -330, 1, 0), BackgroundTransparency = 1, Parent = frame })
	local right = Kit.Panel({ Size = UDim2.new(0, 320, 1, 0), Position = UDim2.fromScale(1, 0), AnchorPoint = Vector2.new(1, 0), Parent = frame, Color = T.Bg })
	local regs = Kit.Label({
		Text = "",
		Font = T.Mono,
		TextSize = 14,
		Wrap = true,
		AlignY = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, -20, 0, 120),
		Position = UDim2.fromOffset(10, 10),
		Parent = right,
	})
	local memView = Kit.Label({
		Text = "",
		Font = T.Mono,
		TextSize = 11,
		Color = T.Subtext,
		AlignY = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, -20, 1, -140),
		Position = UDim2.fromOffset(10, 134),
		Parent = right,
	})
	local sim, running, cycles = nil, false, 0
	local outLog = {}
	local ide
	local push = debounce(1.2, function(t)
		s.op({ k = "code", lang = "asm", text = t }, true)
	end)
	local function reset()
		local bytes, errs = Asm.Assemble(ide:GetText())
		if not bytes then
			ide:SetError(errs[1])
			return false
		end
		ide:SetError(nil)
		local src = HdlLib.ResolveFor("ohm8_cpu")
			.. "\nmodule top(input clk, input rst, input [7:0] inp, output [7:0] out, output h, output [7:0] pc, output [7:0] a, output [1:0] st);\n  ohm8_cpu cpu(.clk(clk), .rst(rst), .in_port(inp), .out_port(out), .halted(h), .pc_dbg(pc), .a_dbg(a), .state_dbg(st));\nendmodule\n"
		sim = VL.Compile(src, "top")
		local mem = sim.d.signals["cpu.mem"].mem
		for i = 1, 256 do
			mem[i] = bytes[i]
		end
		sim:Set("rst", 1)
		sim:Clock("clk", 1)
		sim:Set("rst", 0)
		-- seed with the port's reset value so only values the program writes are listed
		cycles, outLog = 0, { sim:Get("out") }
		ide:ClearConsole()
		local _, listing = Asm.Assemble(ide:GetText())
		for _, l in ipairs(listing) do
			ide:Print(IDE.Escape(l.text))
		end
		return true
	end
	local function stepCpu(n)
		if not sim then return end
		for _ = 1, n do
			if sim:Get("h") == 1 then
				running = false
				break
			end
			sim:Clock("clk", 1)
			cycles += 1
			local o = sim:Get("out")
			if outLog[#outLog] ~= o then
				table.insert(outLog, o)
				ide:Print("<font color='#FCD34D'>OUT ← " .. o .. "</font>")
			end
		end
	end
	ide = IDE.new(left, {
		lang = "asm",
		title = "OHM-8 Assembly",
		consoleTitle = "LISTING · OUTPUT PORT",
		source = (s.state.code and s.state.code.asm ~= "" and s.state.code.asm) or Templates.asm[1][2],
		templates = Templates.asm,
		onChange = function(t)
			push(t)
		end,
		onCompile = function()
			local _, errs = Asm.Assemble(ide:GetText())
			if errs and errs[1] and errs[1].msg then
				ide:SetError(errs[1])
			else
				ide:SetError(nil)
				ide:Status("✓ Assembles", T.Good)
			end
		end,
		onRun = function()
			if reset() then running = true end
		end,
		onStop = function()
			running = false
		end,
		onStep = function()
			if not sim then reset() end
			stepCpu(1)
		end,
	})
	s.setCode = function(lang, code)
		if lang == "asm" then ide:SetText(code) end
	end
	s.flush = function()
		s.op({ k = "code", lang = "asm", text = ide:GetText() }, true)
	end
	local conn = s.Updated:Connect(function()
		if running then stepCpu(6) end
		if sim then
			-- selene: allow(mixed_table)
			local names = { [0] = "FETCH", "OPERAND", "EXECUTE" }
			regs.Text = string.format(
				"OHM-8 CPU (VeriLite RTL)\nPC  %02X    A  %02X (%d)\nIR  %02X    OPR %02X\nZ %d  C %d   state %s\ncycles %d   %s",
				sim:Get("pc"),
				sim:Get("a"),
				sim:Get("a"),
				sim:Get("cpu.ir"),
				sim:Get("cpu.opr"),
				sim:Get("cpu.z"),
				sim:Get("cpu.c"),
				names[sim:Get("st")] or "?",
				cycles,
				sim:Get("h") == 1 and "HALTED" or (running and "RUNNING" or "PAUSED")
			)
			local mem = sim.d.signals["cpu.mem"].mem
			local rows = {}
			for r = 0, 15 do
				local cells = {}
				for c = 0, 7 do
					cells[c + 1] = string.format("%02X", mem[r * 8 + c + 1])
				end
				table.insert(rows, string.format("%02X: %s", r * 8, table.concat(cells, " ")))
			end
			memView.Text = "MEMORY\n" .. table.concat(rows, "\n")
		else
			regs.Text = "Assemble and press Upload & Run.\nThe CPU is a real RTL design simulated by the same HDL engine as the FPGA lab."
		end
	end)
	return frame, conn
end

----------------------------------------------------------------- window
function WS.Open(screen: ScreenGui, s, onClose)
	local conns = {}
	local editor
	local w = Kit.Window(
		screen,
		TITLES[s.kind] .. "  ·  " .. (s.state.lab or "") .. (s.state.sandbox and "  ·  SANDBOX" or ""),
		UDim2.new(1, -40, 1, -40),
		function()
			for _, c in ipairs(conns) do
				c:Disconnect()
			end
			if editor then editor:Destroy() end
			if onClose then onClose() end
		end
	)
	w.root.BackgroundTransparency = 0.6
	-- role badge + invite
	local badge =
		Kit.Chip(w.head, s.role == "viewer" and "VIEW ONLY · " .. (s.state.ownerName or "") or string.upper(s.role), s.role == "viewer" and T.Warn or T.Accent)
	badge.Position = UDim2.new(1, -260, 0, 11)
	if s.role == "owner" and not s.state.personalSlot then
		Kit.Button({
			Text = "Release",
			Size = UDim2.fromOffset(70, 28),
			Position = UDim2.new(1, -120, 0, 8),
			Style = "ghost",
			Parent = w.head,
			TextSize = 12,
			ZIndex = 13,
			OnClick = function()
				Net.Request("Bench.Release", s.id)
				w.close()
			end,
		})
	end
	local body = New(
		"Frame",
		{ Name = "TabBody", Size = UDim2.new(1, 0, 1, -86), Position = UDim2.fromOffset(0, 40), BackgroundTransparency = 1, Parent = w.body, ZIndex = 12 }
	)
	local tabFrames = {}
	local tabs = {}
	local tabsDef = {}
	local function addTab(id, label, frame)
		table.insert(tabs, { id, label })
		tabFrames[id] = frame
	end
	local kind = s.kind
	if kind == "breadboard" or kind == "embedded" or kind == "pi" or kind == "fpga" then
		local cf = New("Frame", { Name = "Circuit", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = body })
		editor = CircuitEditor.new(cf, s, screen)
		addTab("circuit", "Circuit", cf)
		table.insert(
			conns,
			s.Changed:Connect(function(what)
				if what == "circuit" or what == "full" then editor:Redraw() end
			end)
		)
		local tick = 0
		table.insert(
			conns,
			s.Updated:Connect(function()
				tick += 1
				if tick % 2 == 0 and cf.Visible then editor:Live() end
			end)
		)
		-- first-time players get the guided Quick Start on their first breadboard
		if QuickStart.ShouldRun(s) then
			local coach = QuickStart.Attach(editor, s, screen, function()
				if w then w.close() end
			end)
			table.insert(conns, {
				Disconnect = function()
					coach:Destroy()
				end,
			})
		end
	end
	if kind == "embedded" or kind == "breadboard" then
		local cf = New("Frame", { Name = "Code", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = body })
		local _, conn = codeTab(cf, s, "clite")
		table.insert(conns, conn)
		-- embedded benches: build the program from blocks first (they write the CLite in the Code tab)
		if kind == "embedded" then
			local bf = New("Frame", { Name = "Blocks", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = body })
			local be = BlocksEditor.new(bf, s)
			table.insert(
				conns,
				s.Changed:Connect(function(what)
					if what == "code" or what == "full" then be:FromServer() end
				end)
			)
			addTab("blocks", "Blocks", bf)
		end
		addTab("code", "Code (CLite)", cf)
	elseif kind == "pi" then
		local frames, conn = piTabs(body, s, tabsDef)
		table.insert(conns, conn)
		local bf = New("Frame", { Name = "Blocks", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = body })
		local be = BlocksEditor.new(bf, s, s.piBlocks)
		table.insert(
			conns,
			s.Changed:Connect(function(what)
				if what == "pifs" or what == "full" then be:FromServer() end
			end)
		)
		addTab("terminal", "Terminal", frames.terminal)
		addTab("blocks", "Blocks", bf)
		addTab("files", "Editor", frames.files)
		frames.terminal.Visible = false
	elseif kind == "fpga" then
		local frames, conn = fpgaTabs(body, s)
		table.insert(conns, conn)
		addTab("hdl", "HDL", frames.hdl)
		addTab("board", "Board I/O", frames.board)
		addTab("wave", "Waveform", frames.wave)
		frames.hdl.Visible = false
	elseif kind == "cpu" then
		local f, conn = cpuTab(body, s)
		table.insert(conns, conn)
		addTab("cpu", "CPU Console", f)
	elseif kind == "logic" then
		local f = New("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = body })
		local le = LogicEditor.new(f, s, screen)
		table.insert(
			conns,
			s.Changed:Connect(function(what)
				if what == "graph" or what == "full" then le:FromServer() end
			end)
		)
		addTab("logic", "Logic Designer", f)
		editor = le
	elseif kind == "pcb" then
		local f = New("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = body })
		local pe = PcbEditor.new(f, s, screen)
		table.insert(
			conns,
			s.Changed:Connect(function(what)
				if what == "pcb" or what == "full" then pe:FromServer() end
			end)
		)
		addTab("pcb", "PCB Layout", f)
		editor = pe
	elseif kind == "solder" then
		local f = New("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = body })
		local ss = SolderStation.new(f, s, screen)
		table.insert(
			conns,
			s.Changed:Connect(function(what)
				if what == "solder" or what == "full" then ss:FromServer() end
			end)
		)
		table.insert(
			conns,
			s.Updated:Connect(function()
				ss:Live()
			end)
		)
		addTab("solder", "Soldering", f)
		editor = ss
	end
	local _, setActive = Kit.Tabs(w.body, tabs, function(id)
		for tid, f in pairs(tabFrames) do
			f.Visible = tid == id
		end
		if id == "wave" and s.showWave then s.showWave() end
	end)
	tabsDef.setActive = function(id)
		setActive(id)
		for tid, f in pairs(tabFrames) do
			f.Visible = tid == id
		end
	end
	tabsDef.setActive(tabs[1][1])
	if s.state.puzzleBench then
		-- Puzzle Arcade bench: puzzle strip instead of missions; the parts list follows the puzzle's supply
		PuzzlePanel.Confetti = QuickStart.Confetti
		local panel = PuzzlePanel.Mount(w.body, s, screen)
		table.insert(
			conns,
			s.Changed:Connect(function(what)
				if what == "circuit" or what == "full" or what == "graph" or what == "solder" then
					panel.refresh()
					if editor and editor.rebuildCatalog then editor.rebuildCatalog() end
				end
			end)
		)
		table.insert(conns, { Disconnect = panel.destroy })
	else
		missionStrip(w.body, s, screen)
	end
	return w
end

return WS
