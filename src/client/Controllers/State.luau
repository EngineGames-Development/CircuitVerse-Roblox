-- CircuitVerse client state store: the latest server profile plus change signals. UI reads from
-- here; nothing in it is authoritative (the server re-validates everything).
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Signal = require(OW.Shared.Signal)
local Net = require(OW.Net.Net)

local State = {}
State.Profile = nil
State.Changed = Signal.new()
State.Notify = Signal.new()
State.Showcase = {}
State.Leaderboard = nil
State.OpenBench = nil -- current BenchClient session

function State.Init()
	Net.On("profile", function(p)
		State.Profile = p
		State.Changed:Fire(p)
	end)
	Net.On("notify", function(n)
		State.Notify:Fire(n)
	end)
	Net.On("showcase", function(list)
		State.Showcase = list
	end)
	Net.On("leaderboard", function(b)
		State.Leaderboard = b
	end)
	task.spawn(function()
		for _ = 1, 20 do
			local ok, p = Net.Request("Profile.Get")
			if ok and p then
				State.Profile = p
				State.Changed:Fire(p)
				return
			end
			task.wait(1)
		end
	end)
end

function State.Toast(kind: string, title: string, text: string?)
	State.Notify:Fire({ kind = kind, title = title, text = text })
end

return State
