-- CircuitVerse PlotFx: client-side animation of plot devices. The server decides what runs
-- (PlotDeviceService sets FanSpeed on each workspace.PlotDevices.* model); this only spins the fan rotors
-- smoothly at frame rate, which would be wasteful to replicate.
local RunService = game:GetService("RunService")

local PlotFx = {}

local SPIN = 14 -- rad/s at FanSpeed 1

local rotors = {} -- rotor model -> { base, parts = { {part, offset} }, angle }

local function track(rotor: Instance)
	if rotors[rotor] or not rotor:IsA("Model") then return end
	local base = rotor:GetAttribute("BaseCFrame")
	if typeof(base) ~= "CFrame" then return end
	local parts = {}
	for _, p in ipairs(rotor:GetDescendants()) do
		if p:IsA("BasePart") then table.insert(parts, { p, base:ToObjectSpace(p.CFrame) }) end
	end
	rotors[rotor] = { base = base, parts = parts, angle = 0, count = #parts }
end

function PlotFx.Init()
	local function scan()
		local folder = workspace:FindFirstChild("PlotDevices")
		if not folder then return end
		for _, m in ipairs(folder:GetChildren()) do
			local rotor = m:FindFirstChild("Rotor")
			if rotor then
				local r = rotors[rotor]
				-- streaming can deliver a rotor's parts in pieces: re-track until all have arrived
				if r and r.count < #rotor:GetChildren() then rotors[rotor] = nil end
				track(rotor)
			end
		end
		for rotor in pairs(rotors) do
			if not rotor.Parent then rotors[rotor] = nil end
		end
	end
	task.spawn(function()
		while true do
			scan()
			task.wait(2)
		end
	end)
	RunService.RenderStepped:Connect(function(dt)
		for rotor, r in pairs(rotors) do
			local speed = rotor.Parent and rotor.Parent:GetAttribute("FanSpeed") or 0
			if speed > 0.01 then
				r.angle = (r.angle + speed * SPIN * dt) % (math.pi * 2)
				local spin = r.base * CFrame.Angles(0, 0, r.angle)
				for _, entry in ipairs(r.parts) do
					if entry[1].Parent then entry[1].CFrame = spin * entry[2] end
				end
			end
		end
	end)
end

return PlotFx
