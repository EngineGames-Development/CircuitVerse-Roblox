-- CircuitVerse achievements. `stat` counters are incremented server-side by ProgressionService.
local A = {}

A.List = {
	{ id = "first_circuit", name = "First Circuit", desc = "Light your first LED.", stat = "ledMissions", gte = 1, coins = 25 },
	{ id = "first_solder", name = "Hot Tip", desc = "Complete your first soldered board.", stat = "boardsPassed", gte = 1, coins = 40 },
	{ id = "first_program", name = "Hello, World", desc = "Run your first microcontroller program.", stat = "programsRun", gte = 1, coins = 30 },
	{ id = "first_sensor", name = "Sense of Things", desc = "Complete a sensor mission.", stat = "sensorMissions", gte = 1, coins = 40 },
	{ id = "first_pcb", name = "Copper Pusher", desc = "Manufacture your first PCB.", stat = "pcbsMade", gte = 1, coins = 60 },
	{ id = "first_fpga", name = "Gate Array", desc = "Compile your first FPGA design.", stat = "hdlCompiles", gte = 1, coins = 50 },
	{ id = "first_digital", name = "Boolean Mind", desc = "Complete a digital logic mission.", stat = "digitalMissions", gte = 1, coins = 40 },
	{ id = "first_repair", name = "Field Technician", desc = "Repair a returned board.", stat = "repairs", gte = 1, coins = 60 },
	{ id = "first_multiplayer", name = "Better Together", desc = "Collaborate on another engineer's bench.", stat = "collabEdits", gte = 1, coins = 50 },
	{ id = "first_share", name = "Open Hardware", desc = "Share a project with the community.", stat = "projectsShared", gte = 1, coins = 30 },
	{ id = "burnt_led", name = "Magic Smoke", desc = "Burn out an LED (everyone does).", stat = "ledsBurnt", gte = 1, coins = 10 },
	{ id = "contracts_5", name = "Contractor", desc = "Complete 5 engineering contracts.", stat = "contractsDone", gte = 5, coins = 120 },
	{ id = "missions_10", name = "Circuit Architect", desc = "Complete 10 missions.", stat = "missionsDone", gte = 10, coins = 150 },
	{ id = "embedded_dev", name = "Embedded Developer", desc = "Complete every Tier 3 mission.", tierComplete = 3, coins = 200 },
	{ id = "digital_expert", name = "Digital Logic Expert", desc = "Complete every Tier 5 mission.", tierComplete = 5, coins = 250 },
	{ id = "fpga_specialist", name = "FPGA Specialist", desc = "Complete every Tier 6 mission.", tierComplete = 6, coins = 300 },
	{ id = "puzzle_first", name = "Puzzler", desc = "Solve your first puzzle.", stat = "puzzlesSolved", gte = 1, coins = 20 },
	{ id = "puzzle_10", name = "Puzzle Pro", desc = "Solve 10 different puzzles.", stat = "puzzlesSolved", gte = 10, coins = 100 },
	{ id = "stars_30", name = "Star Collector", desc = "Earn 30 puzzle stars.", stat = "puzzleStars", gte = 30, coins = 150 },
	{ id = "stars_60", name = "Constellation", desc = "Earn 60 puzzle stars.", stat = "puzzleStars", gte = 60, coins = 300 },
	{ id = "daily_7", name = "Regular", desc = "Finish 7 daily challenges.", stat = "dailyDone", gte = 7, coins = 200 },
	{ id = "master_engineer", name = "Master Engineer", desc = "Reach the rank of Research Engineer.", rank = 9, coins = 500 },
}

A.ById = {}
for _, a in ipairs(A.List) do
	A.ById[a.id] = a
end

return A
