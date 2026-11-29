-- CircuitVerse PiShell: the simulated, Linux-inspired terminal of the Volta Pi. It is NOT an operating
-- system: every command is a small Luau function from the extensible registry below, operating
-- on the VirtualFS and the bench's BenchRunner. Nothing reaches the host machine.
local Registry = require(script.Parent.Parent.Shared.ComponentRegistry)
local PyParser = require(script.Parent.Parent.Languages.PyLiteParser)

local Shell = {}
Shell.__index = Shell

Shell.Commands = {}
local C = Shell.Commands

local function register(name: string, help: string, fn)
	C[name] = { help = help, fn = fn }
end
Shell.Register = register

function Shell.new(fs, runner)
	local self = setmetatable({}, Shell)
	self.fs = fs
	self.runner = runner
	self.history = {}
	self.procs = {}
	self.nextPid = 101
	self.network = nil
	self.bootTime = runner and runner.time or 0
	return self
end

-- Split a command line into words, honouring "quotes".
local function split(line: string)
	local words = {}
	local i, n = 1, #line
	while i <= n do
		local ch = string.sub(line, i, i)
		if ch == " " or ch == "\t" then
			i += 1
		elseif ch == '"' or ch == "'" then
			local e = string.find(line, ch, i + 1, true) or n + 1
			table.insert(words, string.sub(line, i + 1, e - 1))
			i = e + 1
		else
			local e = string.find(line, "[ \t]", i) or n + 1
			table.insert(words, string.sub(line, i, e - 1))
			i = e
		end
	end
	return words
end

-- Execute one command line. Returns { lines = {...}, clear = bool?, edit = path?, run = {...}? }
function Shell:Exec(line: string)
	line = string.sub(line, 1, 400)
	if line ~= "" then
		table.insert(self.history, line)
		if #self.history > 50 then table.remove(self.history, 1) end
	end
	local res = { lines = {} }
	-- output redirection: cmd > file / cmd >> file
	local cmdPart, op, target = string.match(line, "^(.-)%s*(>>?)%s*(%S+)%s*$")
	if not cmdPart then cmdPart = line end
	local words = split(cmdPart)
	if #words == 0 then return res end
	local name = words[1]
	local cmd = C[name]
	if not cmd then
		table.insert(res.lines, name .. ": command not found (type 'help')")
		return res
	end
	local ok, err = pcall(cmd.fn, self, words, res)
	if not ok then table.insert(res.lines, name .. ": " .. tostring(err)) end
	if op and target then
		local text = table.concat(res.lines, "\n") .. (#res.lines > 0 and "\n" or "")
		res.lines = {}
		local wok, werr = self.fs:Write(target, text, op == ">>")
		if not wok then table.insert(res.lines, "bash: " .. tostring(werr)) end
	end
	return res
end

function Shell:Prompt(): string
	local cwd = self.fs.cwd
	cwd = string.gsub(cwd, "^/home/volta", "~")
	return "volta@volta-pi:" .. cwd .. "$ "
end

----------------------------------------------------------------- commands
register("help", "List commands", function(_sh, _w, res)
	local names = {}
	for k in pairs(C) do
		table.insert(names, k)
	end
	table.sort(names)
	for _, k in ipairs(names) do
		table.insert(res.lines, string.format("  %-10s %s", k, C[k].help))
	end
end)
register("pwd", "Print working directory", function(sh, _w, res)
	table.insert(res.lines, sh.fs.cwd)
end)
register("cd", "Change directory", function(sh, w, res)
	local ok, err = sh.fs:Cd(w[2] or "~")
	if not ok then table.insert(res.lines, "cd: " .. err) end
end)
register("ls", "List files", function(sh, w, res)
	local ok, names = sh.fs:List(w[2] or ".")
	if not ok then
		table.insert(res.lines, "ls: cannot access '" .. names .. "'")
		return
	end
	table.insert(res.lines, #names > 0 and table.concat(names, "  ") or "")
end)
register("mkdir", "Make a directory", function(sh, w, res)
	if not w[2] then
		table.insert(res.lines, "usage: mkdir DIR")
		return
	end
	local ok, err = sh.fs:Mkdir(w[2])
	if not ok then table.insert(res.lines, "mkdir: " .. err) end
end)
register("touch", "Create an empty file", function(sh, w, res)
	if not w[2] then
		table.insert(res.lines, "usage: touch FILE")
		return
	end
	if not sh.fs:Exists(w[2]) then
		local ok, err = sh.fs:Write(w[2], "", false)
		if not ok then table.insert(res.lines, "touch: " .. err) end
	end
end)
register("cat", "Print a file", function(sh, w, res)
	if not w[2] then
		table.insert(res.lines, "usage: cat FILE")
		return
	end
	local ok, data = sh.fs:Read(w[2])
	if not ok then
		table.insert(res.lines, "cat: " .. data .. ": No such file")
		return
	end
	for l in string.gmatch(data .. (string.sub(data, -1) == "\n" and "" or "\n"), "(.-)\n") do
		table.insert(res.lines, l)
	end
end)
register("echo", "Print text (use > file to write)", function(_sh, w, res)
	table.insert(res.lines, table.concat(w, " ", 2))
end)
register("rm", "Remove a file or empty directory", function(sh, w, res)
	if not w[2] then
		table.insert(res.lines, "usage: rm FILE")
		return
	end
	local ok, err = sh.fs:Remove(w[2])
	if not ok then table.insert(res.lines, "rm: " .. err) end
end)
register("clear", "Clear the screen", function(_sh, _w, res)
	res.clear = true
end)
register("history", "Show command history", function(sh, _w, res)
	for i, h in ipairs(sh.history) do
		table.insert(res.lines, string.format("%4d  %s", i, h))
	end
end)
register("edit", "Open a file in the editor", function(sh, w, res)
	if not w[2] then
		table.insert(res.lines, "usage: edit FILE")
		return
	end
	res.edit = sh.fs:Normalize(w[2])
end)
register("nano", "Open a file in the editor", function(sh, w, res)
	C.edit.fn(sh, w, res)
end)
register("compile", "Syntax-check a PyLite file", function(sh, w, res)
	if not w[2] then
		table.insert(res.lines, "usage: compile FILE.py")
		return
	end
	local ok, src = sh.fs:Read(w[2])
	if not ok then
		table.insert(res.lines, "compile: no such file")
		return
	end
	local prog, err = PyParser.Parse(src)
	if prog then
		table.insert(res.lines, "OK: " .. w[2] .. " compiles (" .. #prog.globals .. " top-level statements)")
	else
		table.insert(res.lines, string.format('  File "%s", line %d\nSyntaxError: %s', w[2], err.line, err.msg))
	end
end)
local function runPy(sh, w, res)
	local file = w[2]
	if not file then
		table.insert(res.lines, "usage: python FILE.py")
		return
	end
	local ok, src = sh.fs:Read(file)
	if not ok then
		table.insert(res.lines, "python: can't open file '" .. file .. "': No such file")
		return
	end
	res.run = { path = sh.fs:Normalize(file), source = src, pid = sh.nextPid }
	sh.procs[sh.nextPid] = { pid = sh.nextPid, cmd = "python " .. file, start = sh.runner and sh.runner.time or 0 }
	sh.nextPid += 1
end
register("python", "Run a PyLite program", runPy)
register("python3", "Run a PyLite program", runPy)
register("run", "Run a PyLite program", runPy)
register("ps", "List processes", function(sh, _w, res)
	table.insert(res.lines, "  PID TIME     CMD")
	table.insert(res.lines, "    1 00:00:00 init")
	table.insert(res.lines, "   42 00:00:00 voltad")
	for _, p in pairs(sh.procs) do
		local t = math.floor((sh.runner and sh.runner.time or 0) - p.start)
		table.insert(res.lines, string.format("%5d 00:%02d:%02d %s", p.pid, t // 60, t % 60, p.cmd))
	end
end)
register("kill", "Stop a process", function(sh, w, res)
	local pid = tonumber(w[2])
	if pid and sh.procs[pid] then
		sh.procs[pid] = nil
		res.kill = pid
	else
		table.insert(res.lines, "kill: (" .. tostring(w[2]) .. ") - No such process")
	end
end)
register("gpio", "gpio readall | mode PIN in|out | write PIN 0|1 | read PIN", function(sh, w, res)
	local r = sh.runner
	if not r or not r.board then
		table.insert(res.lines, "gpio: no board")
		return
	end
	local hal = r.hal or r:BuildHal()
	r.hal = hal
	local sub = w[2]
	if sub == "readall" or sub == nil then
		table.insert(res.lines, " BCM | MODE | V     | LEVEL")
		for i = 2, 27 do
			local name = "GPIO" .. i
			local mode = r.modes[name]
			local v = r:PinVolts(name)
			table.insert(res.lines, string.format(" %3d | %-4s | %4.2f  | %d", i, mode == 1 and "OUT" or (mode == 2 and "PUP" or "IN"), v, v > 1.65 and 1 or 0))
		end
	elseif sub == "mode" then
		hal.pinMode(tonumber(w[3]) or -1, (w[4] == "out") and 1 or (w[4] == "up" and 2 or 0))
	elseif sub == "write" then
		hal.digitalWrite(tonumber(w[3]) or -1, w[4] == "1")
	elseif sub == "read" then
		table.insert(res.lines, hal.digitalRead(tonumber(w[3]) or -1) and "1" or "0")
	else
		table.insert(res.lines, "usage: gpio readall | mode PIN in|out|up | write PIN 0|1 | read PIN")
	end
end)
register("i2cdetect", "Scan the I2C bus for devices", function(sh, _w, res)
	local r = sh.runner
	if not r or not r.board then
		table.insert(res.lines, "i2cdetect: no board")
		return
	end
	local hal = r.hal or r:BuildHal()
	local addr = { imu = "0x68", env = "0x76", lcd = "0x27", oled = "0x3c" }
	local found = false
	for kind, a in pairs(addr) do
		if hal.bus(kind) then
			table.insert(res.lines, string.format("  %s  %s", a, kind))
			found = true
		end
	end
	if not found then table.insert(res.lines, "  no devices found (SDA = GPIO2, SCL = GPIO3)") end
end)
register("status", "Show device status", function(sh, _w, res)
	local r = sh.runner
	local files, bytes = sh.fs:Stats()
	local up = math.floor((r and r.time or 0) - sh.bootTime)
	local nprocs = 0
	for _ in pairs(sh.procs) do
		nprocs += 1
	end
	table.insert(res.lines, "Volta Pi (simulated) · CircuitVerse VoltaOS 1.0")
	table.insert(res.lines, string.format("uptime   %dm %ds", up // 60, up % 60))
	table.insert(res.lines, string.format("storage  %d files, %.1f KB / 48 KB", files, bytes / 1024))
	table.insert(res.lines, "procs    " .. (nprocs + 2))
	table.insert(res.lines, "network  " .. (sh.network and ("connected to " .. sh.network) or "offline (use: connect NAME)"))
	if r and r.board then
		local def = Registry.Get(r.board.type)
		table.insert(res.lines, "board    " .. def.name)
	end
end)
register("uname", "System information", function(_sh, _w, res)
	table.insert(res.lines, "VoltaOS 1.0 volta-pi sim-armv8 (not a real Linux kernel)")
end)
register("whoami", "Current user", function(_sh, _w, res)
	table.insert(res.lines, "volta")
end)
register("date", "Virtual time", function(sh, _w, res)
	table.insert(res.lines, string.format("sim time %.2f s", sh.runner and sh.runner.time or 0))
end)
register("df", "Disk usage", function(sh, _w, res)
	local _, bytes = sh.fs:Stats()
	table.insert(res.lines, "Filesystem  Size  Used  Avail")
	table.insert(res.lines, string.format("vfs         48K   %dK   %dK", math.ceil(bytes / 1024), 48 - math.ceil(bytes / 1024)))
end)
register("connect", "connect NETWORK  (join a simulated network)", function(sh, w, res)
	if not w[2] then
		table.insert(res.lines, "usage: connect NETWORK")
		return
	end
	sh.network = string.sub(w[2], 1, 24)
	table.insert(res.lines, "Connected to '" .. sh.network .. "' (simulated). Use net.send/net.recv in PyLite.")
end)
register("ifconfig", "Network interfaces", function(sh, _w, res)
	table.insert(res.lines, "wlan0: " .. (sh.network and ("inet 10.0.0." .. (string.len(sh.network) + 10) .. "  ssid " .. sh.network) or "not connected"))
	table.insert(res.lines, "lo:    inet 127.0.0.1")
end)
register("ping", "ping HOST (simulated)", function(sh, w, res)
	if not sh.network then
		table.insert(res.lines, "ping: network is unreachable")
		return
	end
	for i = 1, 3 do
		table.insert(res.lines, string.format("reply from %s: seq=%d time=%dms", w[2] or "gateway", i, 3 + i))
	end
end)

return Shell
