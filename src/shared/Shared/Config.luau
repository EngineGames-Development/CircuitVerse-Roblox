--!strict
-- CircuitVerse: Electronics Lab: global configuration and design tokens.
-- Every tunable number used by more than one system lives here.
local Config = {}

Config.GameName = "CircuitVerse"
Config.Subtitle = "Electronics Lab"
Config.Version = "0.4.0"
Config.DataVersion = 3

Config.Theme = {
	Bg = Color3.fromRGB(14, 15, 22),
	Panel = Color3.fromRGB(22, 24, 34),
	Panel2 = Color3.fromRGB(30, 33, 46),
	Stroke = Color3.fromRGB(52, 56, 78),
	Text = Color3.fromRGB(232, 234, 245),
	Subtext = Color3.fromRGB(150, 156, 184),
	Accent = Color3.fromRGB(139, 92, 246), -- purple
	Accent2 = Color3.fromRGB(34, 211, 238), -- cyan
	Good = Color3.fromRGB(52, 211, 153),
	Warn = Color3.fromRGB(251, 191, 36),
	Bad = Color3.fromRGB(248, 113, 113),
	Font = Enum.Font.Gotham,
	FontBold = Enum.Font.GothamBold,
	Mono = Enum.Font.Code,
}

Config.WireColors = {
	{ name = "Red", color = Color3.fromRGB(220, 38, 38) },
	{ name = "Black", color = Color3.fromRGB(30, 30, 34) },
	{ name = "Yellow", color = Color3.fromRGB(234, 179, 8) },
	{ name = "Orange", color = Color3.fromRGB(249, 115, 22) },
	{ name = "Blue", color = Color3.fromRGB(37, 99, 235) },
	{ name = "Green", color = Color3.fromRGB(22, 163, 74) },
	{ name = "White", color = Color3.fromRGB(235, 235, 235) },
	{ name = "Purple", color = Color3.fromRGB(147, 51, 234) },
}

export type Rank = { name: string, xp: number }

-- Ranks are earned through engineering XP (missions, challenges, exploration), never purchased.
Config.Ranks = {
	{ name = "Hobbyist", xp = 0 },
	{ name = "Apprentice", xp = 300 },
	{ name = "Electronics Technician", xp = 900 },
	{ name = "Embedded Developer", xp = 2000 },
	{ name = "Hardware Engineer", xp = 3800 },
	{ name = "Digital Engineer", xp = 6000 },
	{ name = "FPGA Engineer", xp = 9000 },
	{ name = "Systems Engineer", xp = 13000 },
	{ name = "Research Engineer", xp = 18000 },
} :: { Rank }

-- Engineering tiers (see docs/systems/TIERS.md). A tier opens new labs, tools and components;
-- sandbox benches ignore tier gates entirely.
Config.Tiers = {
	{ id = 0, name = "Engineering Fundamentals", lab = "Workshop", rank = 1 },
	{ id = 1, name = "Soldering & PCB Assembly", lab = "SolderingLab", rank = 1 },
	{ id = 2, name = "Analog Electronics", lab = "AnalogLab", rank = 2 },
	{ id = 3, name = "Embedded Systems", lab = "EmbeddedLab", rank = 3 },
	{ id = 4, name = "Computing & Single-Board Systems", lab = "ComputerLab", rank = 4 },
	{ id = 5, name = "Digital Logic & Computer Engineering", lab = "DigitalLab", rank = 5 },
	{ id = 6, name = "FPGA Engineering", lab = "FPGALab", rank = 6 },
	{ id = 7, name = "PCB Engineering", lab = "PCBLab", rank = 7 },
	{ id = 8, name = "Advanced Engineering & Systems", lab = "ResearchLab", rank = 8 },
}

Config.Skills = {
	{ id = "circuits", name = "Circuit Fundamentals", icon = "Ω" },
	{ id = "soldering", name = "Soldering", icon = "♨" },
	{ id = "analog", name = "Analog Electronics", icon = "∿" },
	{ id = "embedded", name = "Embedded Programming", icon = "{}" },
	{ id = "computing", name = "Computing Systems", icon = ">_" },
	{ id = "digital", name = "Digital Logic", icon = "&" },
	{ id = "fpga", name = "FPGA Engineering", icon = "◫" },
	{ id = "pcb", name = "PCB Design", icon = "▦" },
	{ id = "debugging", name = "Hardware Debugging", icon = "⌕" },
}
Config.SkillMaxLevel = 10

function Config.SkillLevelFromXp(xp: number): number
	-- level n needs floor(100 * n^1.5) cumulative skill XP
	local lvl = 0
	while lvl < Config.SkillMaxLevel and xp >= math.floor(100 * (lvl + 1) ^ 1.5) do
		lvl += 1
	end
	return lvl
end

function Config.RankFromXp(xp: number): (number, Rank)
	local idx = 1
	for i, r in ipairs(Config.Ranks) do
		if xp >= r.xp then idx = i end
	end
	return idx, Config.Ranks[idx]
end

Config.Limits = {
	ProjectSlotsBase = 6,
	ProjectSlotsPass = 24,
	MaxComponentsPerCircuit = 120,
	MaxWiresPerCircuit = 240,
	MaxCodeLength = 12000,
	MaxHdlLength = 12000,
	MaxProjectBytes = 60000,
	MaxPiFiles = 40,
	StartingCoins = 250,
}

Config.Breadboard = {
	Columns = 30,
	-- y index layout: 0 = top -, 1 = top +, 2..6 = rows a-e, 7..11 = rows f-j, 12 = bottom +, 13 = bottom -
	Rows = 14,
	RowLabels = {
		[0] = "-",
		[1] = "+",
		[2] = "a",
		[3] = "b",
		[4] = "c",
		[5] = "d",
		[6] = "e",
		[7] = "f",
		[8] = "g",
		[9] = "h",
		[10] = "i",
		[11] = "j",
		[12] = "+",
		[13] = "-",
	},
	Pitch = 0.1, -- studs per hole in 3D
}

Config.Simulation = {
	TickRate = 20, -- solver ticks per second (client)
	Substeps = 10, -- transient substeps per tick => dt = 5 ms
	Gmin = 1e-9,
	-- an LED only counts as lit (glow, mission checks) above this forward current. Without it an LED whose
	-- cathode goes nowhere "conducts" a few nA through gmin and reads as on.
	LedVisibleCurrent = 1e-4,
	MaxNonlinearIterations = 40,
	LogicHigh = 2.5,
}

return Config
