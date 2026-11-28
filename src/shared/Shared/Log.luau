--!strict
-- CircuitVerse Log: tagged logging with levels. Debug output is silent unless Log.Verbose is set.
local Log = {}
Log.__index = Log
Log.Verbose = false

export type Logger = typeof(setmetatable({} :: { tag: string }, Log))

function Log.new(tag: string): Logger
	return setmetatable({ tag = tag }, Log)
end

function Log:Info(fmt: string, ...: any)
	print(string.format("[CV/%s] " .. fmt, self.tag, ...))
end

function Log:Warn(fmt: string, ...: any)
	warn(string.format("[CV/%s] " .. fmt, self.tag, ...))
end

function Log:Debug(fmt: string, ...: any)
	if Log.Verbose then
		print(string.format("[CV/%s] " .. fmt, self.tag, ...))
	end
end

return Log
