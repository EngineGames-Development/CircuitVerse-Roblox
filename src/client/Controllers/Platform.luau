-- CircuitVerse Platform: one place to ask "how is this player playing?" so the UI can adapt.
--
--   Platform.Input()    -> "mouse" | "touch" | "gamepad" | "vr" (follows the last input used; VR wins)
--   Platform.Compact()  -> true on small screens (phones, small windows): drawers instead of side panels
--   Platform.Pointerless() -> true when there is no hovering pointer (touch, gamepad): tap/select to preview
--   Platform.IsPress(input) / Platform.IsMove(input): press and drag inputs across mouse, touch and gamepad
--   Platform.Changed: fires when the input kind or the compact state changes
-- Studio tests can force a platform with Platform.Override = { input = "touch", compact = true }.
local UserInputService = game:GetService("UserInputService")
local VRService = game:GetService("VRService")
local Signal = require(game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse").Shared.Signal)

local Platform = {}
Platform.Changed = Signal.new()
Platform.Override = nil

-- below this logical size the full desktop layout (parts list + board + instruments side by side) doesn't fit
local COMPACT_W, COMPACT_H = 1100, 600

local GAMEPAD = {
	[Enum.UserInputType.Gamepad1] = true,
	[Enum.UserInputType.Gamepad2] = true,
	[Enum.UserInputType.Gamepad3] = true,
	[Enum.UserInputType.Gamepad4] = true,
}
local MOUSE = {
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.MouseButton2] = true,
	[Enum.UserInputType.MouseButton3] = true,
	[Enum.UserInputType.MouseMovement] = true,
	[Enum.UserInputType.MouseWheel] = true,
	[Enum.UserInputType.Keyboard] = true,
}

local function kindOf(t: Enum.UserInputType): string?
	if t == Enum.UserInputType.Touch then return "touch" end
	if GAMEPAD[t] then return "gamepad" end
	if MOUSE[t] then return "mouse" end
	return nil
end

local function initialKind(): string
	if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then return "touch" end
	if UserInputService.GamepadEnabled and not UserInputService.MouseEnabled then return "gamepad" end
	return kindOf(UserInputService:GetLastInputType()) or "mouse"
end

local current = initialKind()

function Platform.Input(): string
	if Platform.Override and Platform.Override.input then return Platform.Override.input end
	if VRService.VREnabled then return "vr" end
	return current
end

function Platform.Pointerless(): boolean
	local k = Platform.Input()
	return k == "touch" or k == "gamepad"
end

function Platform.ViewportSize(): Vector2
	local cam = workspace.CurrentCamera
	return cam and cam.ViewportSize or Vector2.new(1280, 720)
end

function Platform.Compact(): boolean
	if Platform.Override and Platform.Override.compact ~= nil then return Platform.Override.compact end
	local v = Platform.ViewportSize()
	return v.X < COMPACT_W or v.Y < COMPACT_H
end

function Platform.IsPress(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch or input.KeyCode == Enum.KeyCode.ButtonA
end

function Platform.IsMove(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch
end

local lastCompact = nil
local started = false
function Platform.Init()
	if started then return end
	started = true
	lastCompact = Platform.Compact()
	UserInputService.LastInputTypeChanged:Connect(function(t)
		local k = kindOf(t)
		if k and k ~= current then
			current = k
			Platform.Changed:Fire("input")
		end
	end)
	local function watchCamera()
		local cam = workspace.CurrentCamera
		if not cam then return end
		cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			local c = Platform.Compact()
			if c ~= lastCompact then
				lastCompact = c
				Platform.Changed:Fire("compact")
			end
		end)
	end
	watchCamera()
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)
end

return Platform
