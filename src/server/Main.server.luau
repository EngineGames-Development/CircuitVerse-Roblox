-- CircuitVerse server bootstrap: initialises services in dependency order, then starts them.
local Services = script.Parent:WaitForChild("Services")
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Net = require(OW.Net.Net)
local Log = require(OW.Shared.Log)
local log = Log.new("Boot")

local order = {
	{ "Data", "DataService" },
	{ "Progression", "ProgressionService" },
	{ "Bench", "BenchService" },
	{ "PlotDevices", "PlotDeviceService" },
	{ "Missions", "MissionService" },
	{ "Puzzles", "PuzzleService" },
	{ "Projects", "ProjectService" },
	{ "Shop", "ShopService" },
	{ "Monetization", "MonetizationService" },
	{ "Social", "SocialService" },
}

local services = {}
for _, entry in ipairs(order) do
	services[entry[1]] = require(Services:WaitForChild(entry[2]))
end
Net.Init()
for _, entry in ipairs(order) do
	local s = services[entry[1]]
	if s.Init then s.Init(services) end
end
for _, entry in ipairs(order) do
	local s = services[entry[1]]
	if s.Start then
		local ok, err = pcall(s.Start)
		if not ok then log:Warn("%s failed to start: %s", entry[2], tostring(err)) end
	end
end
log:Info("CircuitVerse server ready (v%s)", require(OW.Shared.Config).Version)
