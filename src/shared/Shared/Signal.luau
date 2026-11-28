--!strict
-- CircuitVerse Signal: a minimal typed event (used as the in-process event bus between services
-- and between client controllers). Handlers run on separate threads so one error cannot break others.
local Signal = {}
Signal.__index = Signal

export type Connection = { Disconnect: (self: any) -> () }

function Signal.new()
	return setmetatable({ handlers = {} :: { (...any) -> () } }, Signal)
end

function Signal:Connect(fn: (...any) -> ()): Connection
	table.insert(self.handlers, fn)
	local handlers = self.handlers
	return {
		Disconnect = function()
			local i = table.find(handlers, fn)
			if i then table.remove(handlers, i) end
		end,
	}
end

function Signal:Fire(...: any)
	for _, fn in ipairs(table.clone(self.handlers)) do
		task.spawn(fn, ...)
	end
end

return Signal
