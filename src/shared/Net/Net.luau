-- CircuitVerse Net: one RemoteFunction ("Request") and one RemoteEvent ("Push") carry every message.
-- The server registers named actions with a rate limit and a handler; every payload is treated as
-- untrusted and validated by the handler (see Net/Check). Clients call Net.Request(action, payload)
-- and subscribe to server pushes with Net.On(topic, fn).
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = {}

local FOLDER = "CircuitVerseRemotes"
local IS_SERVER = RunService:IsServer()

local function remotes()
	if IS_SERVER then
		local f = ReplicatedStorage:FindFirstChild(FOLDER)
		if not f then
			f = Instance.new("Folder")
			f.Name = FOLDER
			local rf = Instance.new("RemoteFunction")
			rf.Name = "Request"
			rf.Parent = f
			local re = Instance.new("RemoteEvent")
			re.Name = "Push"
			re.Parent = f
			local ur = Instance.new("UnreliableRemoteEvent")
			ur.Name = "Stream"
			ur.Parent = f
			f.Parent = ReplicatedStorage
		end
		return f
	end
	return ReplicatedStorage:WaitForChild(FOLDER)
end

----------------------------------------------------------------- server
if IS_SERVER then
	local handlers = {}
	local buckets = {} -- [player][action] = { tokens, last }
	local log = require(script.Parent.Parent.Shared.Log).new("Net")

	-- spec: { rate = calls per second (sustained), burst = max burst, handler = fn(player, payload) -> any }
	function Net.Handle(action: string, spec)
		assert(not handlers[action], "duplicate action " .. action)
		spec.rate = spec.rate or 5
		spec.burst = spec.burst or math.max(3, spec.rate * 2)
		handlers[action] = spec
	end

	local function allow(player: Player, action: string, spec): boolean
		local pb = buckets[player]
		if not pb then
			pb = {}
			buckets[player] = pb
		end
		local b = pb[action]
		local now = os.clock()
		if not b then
			b = { tokens = spec.burst, last = now }
			pb[action] = b
		end
		b.tokens = math.min(spec.burst, b.tokens + (now - b.last) * spec.rate)
		b.last = now
		if b.tokens < 1 then return false end
		b.tokens -= 1
		return true
	end

	function Net.Init()
		local f = remotes()
		f.Request.OnServerInvoke = function(player: Player, action: any, payload: any)
			if typeof(action) ~= "string" or #action > 40 then return { ok = false, err = "Bad request" } end
			local spec = handlers[action]
			if not spec then return { ok = false, err = "Unknown action" } end
			if not allow(player, action, spec) then return { ok = false, err = "Slow down a little!", rate = true } end
			local ok, res, extra = pcall(spec.handler, player, payload)
			if not ok then
				if typeof(res) == "table" and res.userError then return { ok = false, err = res.msg } end
				log:Warn("handler %s failed for %s: %s", action, player.Name, tostring(res))
				return { ok = false, err = "Server error" }
			end
			if res == nil then return { ok = true } end
			if typeof(res) == "table" and res.__error then return { ok = false, err = res.__error } end
			return { ok = true, data = res, extra = extra }
		end
		game:GetService("Players").PlayerRemoving:Connect(function(p)
			buckets[p] = nil
		end)
	end

	-- Raise a user-facing error from a handler.
	function Net.Fail(msg: string): never
		error({ userError = true, msg = msg }, 0)
	end

	function Net.Push(player: Player, topic: string, data: any)
		remotes().Push:FireClient(player, topic, data)
	end

	function Net.PushAll(topic: string, data: any)
		remotes().Push:FireAllClients(topic, data)
	end

	function Net.Stream(player: Player, topic: string, data: any)
		remotes().Stream:FireClient(player, topic, data)
	end
else
	----------------------------------------------------------------- client
	local listeners = {}
	local connected = false

	local function connect()
		if connected then return end
		connected = true
		local f = remotes()
		local function dispatch(topic, data)
			local ls = listeners[topic]
			if ls then
				for _, fn in ipairs(ls) do
					task.spawn(fn, data)
				end
			end
		end
		f.Push.OnClientEvent:Connect(dispatch)
		f:WaitForChild("Stream").OnClientEvent:Connect(dispatch)
	end

	-- Returns ok, data|err
	function Net.Request(action: string, payload: any?): (boolean, any)
		connect()
		local ok, res = pcall(function()
			return remotes().Request:InvokeServer(action, payload)
		end)
		if not ok then return false, "Connection problem" end
		if typeof(res) ~= "table" then return false, "Bad response" end
		if res.ok then return true, res.data end
		return false, res.err
	end

	function Net.On(topic: string, fn)
		connect()
		listeners[topic] = listeners[topic] or {}
		table.insert(listeners[topic], fn)
	end
end

return Net
