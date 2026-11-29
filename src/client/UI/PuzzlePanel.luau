-- CircuitVerse PuzzlePanel: the strip at the bottom of a Puzzle Arcade bench (in place of the mission strip),
-- the puzzle picker and the star result. The server loads puzzles, enforces their rules and rates them;
-- this only shows the state and sends requests.
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Net = require(OW.Net.Net)
local Kit = require(script.Parent.Kit)
local State = require(script.Parent.Parent.Controllers.State)
local T = Kit.Theme
local New = Kit.New

local PuzzlePanel = {}
PuzzlePanel.Confetti = nil -- set by Workstation (QuickStart's celebration)

local GOLD = Color3.fromRGB(253, 224, 71)

local function starText(n: number): string
	return string.rep("★", n) .. string.rep("☆", 3 - n)
end

-- pieces the player added: everything on the board that the puzzle didn't bolt down (gates on a logic puzzle)
function PuzzlePanel.Pieces(s): number
	local pz = s.state.puzzle
	if not pz then return 0 end
	if s.kind == "logic" then
		local data = s.state.graph
		local n = 0
		for _, row in ipairs(typeof(data) == "table" and data.n or {}) do
			if row[2] ~= "INPUT" and row[2] ~= "OUTPUT" and row[2] ~= "CLOCK" then
				n += 1
			end
		end
		return n
	end
	if not s.circuit then return 0 end
	local locked = {}
	for _, id in ipairs(pz.locked or {}) do
		locked[id] = true
	end
	local n = 0
	for id in pairs(s.circuit.comps) do
		if not locked[id] then
			n += 1
		end
	end
	for id in pairs(s.circuit.wires) do
		if not locked[id] then
			n += 1
		end
	end
	return n
end

function PuzzlePanel.Mount(parent: Instance, s, screen: ScreenGui)
	local strip = Kit.Panel({
		Name = "PuzzleStrip",
		Size = UDim2.new(1, 0, 0, 40),
		Position = UDim2.fromScale(0, 1),
		AnchorPoint = Vector2.new(0, 1),
		Parent = parent,
		Color = T.Panel2,
	})
	local title = Kit.Label({
		Text = "",
		Font = T.FontBold,
		TextSize = 13,
		Size = UDim2.new(1, -560, 1, 0),
		Position = UDim2.fromOffset(110, 0),
		Parent = strip,
		Truncate = true,
	})
	local pieces = Kit.Label({
		Text = "",
		TextSize = 13,
		Color = GOLD,
		Size = UDim2.fromOffset(180, 40),
		Position = UDim2.new(1, -446, 0, 0),
		AlignX = Enum.TextXAlignment.Right,
		Parent = strip,
	})
	local list = nil -- last Puzzle.List answer
	local daily = nil -- last Puzzle.Daily answer
	local picker, resultBox = nil, nil

	local function current()
		local pz = s.state.puzzle
		if not (pz and list) then return nil, nil end
		for i, p in ipairs(list) do
			if p.id == pz.id then return p, i end
		end
		return nil, nil
	end
	local function refresh()
		local p, i = current()
		if not p then
			title.Text = s.state.puzzle and "Loading puzzle…" or "Pick a puzzle to start"
			pieces.Text = ""
			return
		end
		title.Text = string.format("Puzzle %d/%d · %s  —  %s", i, #list, p.title, p.goal)
		if p.metric == "none" then
			pieces.Text = "Solve it for ★★★"
		elseif p.metric == "quality" then
			local q = s.state.solder and s.state.solder.quality or 0
			pieces.Text = string.format("Quality %d%%   ★★★ ≥%d · ★★ ≥%d", q, p.stars[1], p.stars[2])
		else
			pieces.Text = string.format(
				"%s %d   ★★★ ≤%d · ★★ ≤%d",
				p.metric == "gates" and "Gates" or "Pieces",
				PuzzlePanel.Pieces(s),
				p.stars[1],
				p.stars[2]
			)
		end
	end
	local function load()
		local ok, res = Net.Request("Puzzle.List", { bench = s.id })
		if ok then list = res end
		local okD, resD = Net.Request("Puzzle.Daily")
		if okD then daily = resD end
		refresh()
	end
	local function start(id: string)
		if s.role ~= "owner" then
			State.Toast("warn", "View only", "Claim a free puzzle bench to play.")
			return
		end
		local ok, err = Net.Request("Puzzle.Start", { bench = s.id, puzzle = id })
		if not ok then
			State.Toast("error", "Can't start the puzzle", err)
			return
		end
		Kit.Sound("mission")
		if picker then picker.close() end
		if resultBox then resultBox.close() end
	end
	local function openPicker()
		load()
		if not list then return end
		if picker then picker.close() end
		picker = Kit.Window(
			screen,
			(s.state.lab == "Puzzle Arcade" and "Puzzle Arcade" or (s.state.lab or "") .. " · taster puzzles"),
			UDim2.fromOffset(620, 460),
			function()
				picker = nil
			end
		)
		local sc = Kit.Scroll({ Parent = picker.body, Gap = 8 })
		local earned = 0
		for _, p in ipairs(list) do
			earned += p.best or 0
		end
		if daily then
			local hrs = math.floor(daily.secondsLeft / 3600)
			local here = daily.lab == s.state.lab
			Kit.Label({
				Name = "DailyBanner",
				Text = string.format(
					"%s TODAY'S CHALLENGE: %s%s  ·  %s  ·  streak %d%s",
					daily.done and "✓" or "★",
					daily.title,
					here and "" or (" (" .. daily.lab .. ")"),
					daily.done and "done, back tomorrow" or string.format("★★★ it for ◆%d+ (%dh left)", daily.coins, hrs),
					daily.streak,
					daily.streak > 1 and " 🔥" or ""
				),
				Font = T.FontBold,
				TextSize = 13,
				Wrap = true,
				AutoY = true,
				Color = daily.done and T.Good or Color3.fromRGB(253, 186, 116),
				Size = UDim2.new(1, -10, 0, 0),
				Parent = sc,
				Order = -2,
			})
		end
		Kit.Label({
			Name = "StarTotal",
			Text = string.format("★ %d / %d stars here", earned, #list * 3),
			Font = T.FontBold,
			TextSize = 16,
			Color = GOLD,
			Size = UDim2.new(1, -10, 0, 24),
			Parent = sc,
			Order = -1,
		})
		Kit.Label({
			Text = "Short puzzles: a few parts, one goal. Stars come from solving it neatly: fewer pieces, fewer gates or a better board.",
			Wrap = true,
			AutoY = true,
			Color = T.Subtext,
			Size = UDim2.new(1, -10, 0, 0),
			Parent = sc,
			Order = 0,
		})
		for i, p in ipairs(list) do
			local row = New("TextButton", {
				Name = "Puzzle_" .. p.id,
				Size = UDim2.new(1, -10, 0, 58),
				BackgroundColor3 = T.Panel,
				AutoButtonColor = false,
				Text = "",
				LayoutOrder = i,
				Parent = sc,
			}, { Kit.Corner(8) })
			local isDaily = daily and daily.id == p.id
			if isDaily then Kit.Stroke(Color3.fromRGB(253, 186, 116), 2).Parent = row end
			Kit.Label({
				Text = i .. ". " .. p.title .. (isDaily and "   ★ TODAY" or ""),
				Font = T.FontBold,
				TextSize = 15,
				Size = UDim2.new(1, -150, 0, 26),
				Position = UDim2.fromOffset(12, 4),
				Parent = row,
			})
			Kit.Label({
				Text = p.goal,
				TextSize = 12,
				Color = T.Subtext,
				Size = UDim2.new(1, -150, 0, 24),
				Position = UDim2.fromOffset(12, 28),
				Truncate = true,
				Parent = row,
			})
			Kit.Label({
				Text = starText(p.best or 0),
				TextSize = 22,
				Color = (p.best or 0) > 0 and GOLD or T.Subtext,
				Size = UDim2.fromOffset(120, 58),
				Position = UDim2.new(1, -130, 0, 0),
				AlignX = Enum.TextXAlignment.Right,
				Parent = row,
			})
			row.Activated:Connect(function()
				Kit.Click()
				start(p.id)
			end)
		end
	end
	local function showResult(res)
		if resultBox then resultBox.close() end
		local p, i = current()
		resultBox = Kit.Window(screen, res.passed and "Solved!" or "Not yet", UDim2.fromOffset(500, 360), function()
			resultBox = nil
		end)
		local sc = Kit.Scroll({ Parent = resultBox.body, Gap = 6 })
		if res.passed then
			Kit.Label({
				Text = starText(res.stars),
				TextSize = 44,
				Color = GOLD,
				AlignX = Enum.TextXAlignment.Center,
				Size = UDim2.new(1, -10, 0, 56),
				Parent = sc,
				Order = 0,
			})
			local line = ""
			if p and p.metric == "quality" then
				line = string.format("Board quality %d%%%s", res.pieces, res.stars < 3 and string.format("  ·  3 stars at %d%%", p.stars[1]) or "")
			elseif p and p.metric ~= "none" then
				local unit = p.metric == "gates" and "gates" or "pieces"
				line = string.format("%d %s%s", res.pieces, unit, res.stars < 3 and string.format("  ·  3 stars with %d or fewer", p.stars[1]) or "")
			end
			Kit.Label({
				Text = line,
				Color = T.Subtext,
				AlignX = Enum.TextXAlignment.Center,
				Size = UDim2.new(1, -10, 0, 22),
				Parent = sc,
				Order = 1,
			})
		end
		for k, r in ipairs(res.results) do
			Kit.Label({
				Text = (r.ok and "✓ " or "✗ ") .. r.text,
				Wrap = true,
				AutoY = true,
				Size = UDim2.new(1, -10, 0, 0),
				Color = r.ok and T.Good or T.Bad,
				Order = 1 + k,
				Parent = sc,
			})
		end
		if res.daily then
			Kit.Label({
				Name = "DailyReward",
				Text = string.format(
					"Daily challenge done! +%d XP · ◆ +%d · streak %d%s",
					res.daily.xp,
					res.daily.coins,
					res.daily.streak,
					res.daily.streak > 1 and " 🔥" or ""
				),
				Font = T.FontBold,
				Color = Color3.fromRGB(253, 186, 116),
				Wrap = true,
				AutoY = true,
				Size = UDim2.new(1, -10, 0, 0),
				Order = 49,
				Parent = sc,
			})
		end
		if res.reward then
			Kit.Label({
				Text = string.format("+%d XP%s", res.reward.xp, res.reward.coins > 0 and string.format("  ·  ◆ +%d", res.reward.coins) or ""),
				Font = T.FontBold,
				Color = GOLD,
				Order = 50,
				Parent = sc,
			})
		end
		if res.passed and list and i and list[i + 1] then
			local nextId = list[i + 1].id
			Kit.Button({
				Name = "NextPuzzle",
				Text = "Next puzzle ▶",
				Style = "primary",
				Size = UDim2.fromOffset(160, 34),
				Order = 60,
				Parent = sc,
				OnClick = function()
					start(nextId)
				end,
			})
		end
	end

	Kit.Button({
		Name = "PuzzlesButton",
		Text = "☰ Puzzles",
		Size = UDim2.fromOffset(98, 30),
		Position = UDim2.fromOffset(6, 5),
		Style = "ghost",
		Parent = strip,
		OnClick = openPicker,
	})
	Kit.Button({
		Name = "HintButton",
		Text = "Hint",
		Size = UDim2.fromOffset(60, 30),
		Position = UDim2.new(1, -258, 0, 5),
		Style = "ghost",
		Parent = strip,
		OnClick = function()
			local p = current()
			if p then State.Toast("info", "Hint · " .. p.title, p.hint) end
		end,
	})
	Kit.Button({
		Name = "ResetButton",
		Text = "Reset",
		Size = UDim2.fromOffset(64, 30),
		Position = UDim2.new(1, -192, 0, 5),
		Style = "ghost",
		Parent = strip,
		OnClick = function()
			-- back to the puzzle's start on any station: reload it
			if s.state.puzzle then start(s.state.puzzle.id) end
		end,
	})
	Kit.Button({
		Name = "CheckButton",
		Text = "Check ★",
		Size = UDim2.fromOffset(118, 30),
		Position = UDim2.new(1, -124, 0, 5),
		Style = "primary",
		Parent = strip,
		OnClick = function()
			if not s.state.puzzle then
				openPicker()
				return
			end
			if s.flush then s.flush() end
			title.Text = "Testing your circuit…"
			local ok, res = Net.Request("Puzzle.Submit", { bench = s.id })
			if not ok then
				refresh()
				State.Toast("error", "Couldn't check", res)
				return
			end
			if res.reward or res.daily then load() end
			refresh()
			Kit.Sound(res.passed and "success" or "error")
			if res.passed and PuzzlePanel.Confetti then PuzzlePanel.Confetti(screen) end
			showResult(res)
		end,
	})
	load()
	if not s.state.puzzle and s.role == "owner" then task.defer(openPicker) end
	-- quiet edits (logic graphs, code) don't echo back as change events: keep the counter fresh
	task.spawn(function()
		while strip.Parent do
			task.wait(0.5)
			if strip.Parent then refresh() end
		end
	end)
	return {
		refresh = refresh,
		destroy = function()
			if picker then picker.close() end
			if resultBox then resultBox.close() end
		end,
	}
end

return PuzzlePanel
