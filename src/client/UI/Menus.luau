-- CircuitVerse menus: missions, career (ranks/skills/achievements), parts inventory, shop, projects,
-- social (collaboration, showcase, leaderboards), learning paths and settings.
local Players = game:GetService("Players")
local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Config = require(OW.Shared.Config)
local Registry = require(OW.Shared.ComponentRegistry)
local Missions = require(OW.Content.Missions)
local Achievements = require(OW.Content.Achievements)
local Shop = require(OW.Content.ShopCatalog)
local Monet = require(OW.Content.MonetizationConfig)
local Net = require(OW.Net.Net)
local Kit = require(script.Parent.Kit)
local State = require(script.Parent.Parent.Controllers.State)
local T = Kit.Theme
local New = Kit.New

local Menus = {}
local screen
local current

local function open(title, size)
	if current then current.close() end
	current = Kit.Window(screen, title, size or UDim2.fromOffset(900, 600), function()
		current = nil
	end)
	return current
end

local function card(parent, h, order)
	local f = Kit.Panel({ Size = UDim2.new(1, -8, 0, h), Position = UDim2.new(), AnchorPoint = Vector2.new(), Parent = parent, Color = T.Panel2 })
	f.LayoutOrder = order or 0
	f.ZIndex = 13
	return f
end

local STATION_NAMES = {
	breadboard = "Breadboard bench",
	embedded = "Embedded station",
	pi = "Volta Pi terminal",
	fpga = "FPGA workstation",
	logic = "Logic designer",
	cpu = "CPU console",
	pcb = "PCB terminal",
	solder = "Soldering station",
}

----------------------------------------------------------------- missions
function Menus.Missions()
	local w = open("Missions & Contracts")
	local p = State.Profile
	local left = Kit.Scroll({ Size = UDim2.new(0.62, -6, 1, 0), Parent = w.body, Gap = 6, ZIndex = 13 })
	local right = Kit.Scroll({ Size = UDim2.new(0.38, -6, 1, 0), Position = UDim2.new(0.62, 6, 0, 0), Parent = w.body, Gap = 6, ZIndex = 13 })
	local order = 0
	for tier = 0, 8 do
		order += 1
		local t = Config.Tiers[tier + 1]
		local unlocked = p and p.tier >= tier
		Kit.Label({
			Text = string.format("TIER %d · %s%s", tier, string.upper(t.name), unlocked and "" or "  🔒 rank " .. Config.Ranks[t.rank].name),
			Font = T.FontBold,
			TextSize = 12,
			Color = unlocked and T.Accent2 or T.Subtext,
			Order = order,
			Parent = left,
			ZIndex = 13,
		})
		for _, m in ipairs(Missions.ForTier(tier)) do
			order += 1
			local done = p and p.missions and p.missions[m.id]
			local c = card(left, 58, order)
			Kit.Label({
				Text = (done and "✓ " or "") .. m.title,
				Font = T.FontBold,
				TextSize = 14,
				Color = done and T.Good or T.Text,
				Size = UDim2.new(1, -150, 0, 20),
				Position = UDim2.fromOffset(12, 6),
				Parent = c,
				ZIndex = 14,
			})
			Kit.Label({
				Text = m.brief,
				TextSize = 12,
				Color = T.Subtext,
				Truncate = true,
				Size = UDim2.new(1, -150, 0, 18),
				Position = UDim2.fromOffset(12, 30),
				Parent = c,
				ZIndex = 14,
			})
			Kit.Label({
				Text = STATION_NAMES[m.station] .. "\n" .. m.xp .. " XP · ◆" .. m.coins,
				TextSize = 11,
				Color = T.Subtext,
				AlignX = Enum.TextXAlignment.Right,
				Size = UDim2.fromOffset(130, 40),
				Position = UDim2.new(1, -140, 0, 8),
				Parent = c,
				ZIndex = 14,
			})
		end
	end
	Kit.Label({ Text = "TODAY'S CONTRACTS", Font = T.FontBold, TextSize = 12, Color = T.Accent2, Parent = right, Order = 0, ZIndex = 13 })
	Kit.Label({
		Text = "Fictional companies post procedurally generated engineering jobs every day. Submit them from the matching station.",
		TextSize = 12,
		Color = T.Subtext,
		Wrap = true,
		AutoY = true,
		Size = UDim2.new(1, -8, 0, 0),
		Parent = right,
		Order = 1,
		ZIndex = 13,
	})
	task.spawn(function()
		local ok, list = Net.Request("Contracts.List")
		if not ok then return end
		for i, c in ipairs(list) do
			local f = card(right, 96, 10 + i)
			Kit.Label({
				Text = c.company,
				TextSize = 11,
				Color = T.Accent2,
				Size = UDim2.new(1, -16, 0, 16),
				Position = UDim2.fromOffset(10, 6),
				Parent = f,
				ZIndex = 14,
			})
			Kit.Label({
				Text = (c.done and "✓ " or "") .. c.title,
				Font = T.FontBold,
				TextSize = 13,
				Size = UDim2.new(1, -16, 0, 18),
				Position = UDim2.fromOffset(10, 22),
				Parent = f,
				ZIndex = 14,
			})
			Kit.Label({
				Text = c.brief,
				TextSize = 11,
				Color = T.Subtext,
				Wrap = true,
				Size = UDim2.new(1, -16, 0, 30),
				Position = UDim2.fromOffset(10, 42),
				Parent = f,
				ZIndex = 14,
			})
			Kit.Label({
				Text = STATION_NAMES[c.station] .. " · " .. c.xp .. " XP · ◆" .. c.coins,
				TextSize = 11,
				Color = Color3.fromRGB(253, 224, 71),
				Size = UDim2.new(1, -16, 0, 14),
				Position = UDim2.fromOffset(10, 76),
				Parent = f,
				ZIndex = 14,
			})
		end
	end)
end

----------------------------------------------------------------- career
function Menus.Career()
	local w = open("Engineering Career")
	local p = State.Profile
	if not p then return end
	local sc = Kit.Scroll({ Parent = w.body, Gap = 8, ZIndex = 13 })
	local head = card(sc, 90, 1)
	Kit.Label({
		Text = p.rank,
		Font = T.FontBold,
		TextSize = 24,
		Size = UDim2.new(1, -20, 0, 30),
		Position = UDim2.fromOffset(14, 10),
		Parent = head,
		ZIndex = 14,
	})
	Kit.Label({
		Text = string.format("%d XP · Tier %d (%s) · ◆ %d", p.xp, p.tier, Config.Tiers[p.tier + 1].name, p.coins),
		Color = T.Subtext,
		Size = UDim2.new(1, -20, 0, 20),
		Position = UDim2.fromOffset(14, 42),
		Parent = head,
		ZIndex = 14,
	})
	local rankRow = New(
		"Frame",
		{ Size = UDim2.new(1, -20, 0, 18), Position = UDim2.fromOffset(14, 66), BackgroundTransparency = 1, Parent = head, ZIndex = 14 },
		{ Kit.List(Enum.FillDirection.Horizontal, 3) }
	)
	for i, r in ipairs(Config.Ranks) do
		local chip = Kit.Chip(rankRow, r.name, i <= p.rankIndex and T.Accent or T.Bg, i)
		chip.TextSize = 10
		chip.ZIndex = 14
	end
	Kit.Label({ Text = "SKILLS", Font = T.FontBold, TextSize = 12, Color = T.Accent2, Parent = sc, Order = 2, ZIndex = 13 })
	local grid = New(
		"Frame",
		{ Size = UDim2.new(1, -8, 0, 250), BackgroundTransparency = 1, LayoutOrder = 3, Parent = sc, ZIndex = 13 },
		{ New("UIGridLayout", { CellSize = UDim2.new(0.33, -6, 0, 76), CellPadding = UDim2.fromOffset(8, 8) }) }
	)
	for _, sk in ipairs(Config.Skills) do
		local st = p.skills[sk.id] or { xp = 0, level = 0 }
		local f = Kit.Panel({ Parent = grid, Color = T.Panel2 })
		f.ZIndex = 13
		Kit.Label({
			Text = sk.icon .. "  " .. sk.name,
			Font = T.FontBold,
			TextSize = 13,
			Size = UDim2.new(1, -16, 0, 20),
			Position = UDim2.fromOffset(10, 8),
			Parent = f,
			ZIndex = 14,
		})
		Kit.Label({
			Text = "Level " .. st.level .. " / " .. Config.SkillMaxLevel .. "  ·  " .. st.xp .. " XP",
			TextSize = 12,
			Color = T.Subtext,
			Size = UDim2.new(1, -16, 0, 18),
			Position = UDim2.fromOffset(10, 30),
			Parent = f,
			ZIndex = 14,
		})
		local nextXp = math.floor(100 * (st.level + 1) ^ 1.5)
		local prevXp = st.level > 0 and math.floor(100 * st.level ^ 1.5) or 0
		local set, bar = Kit.Bar(f, UDim2.new(1, -20, 0, 6), T.Accent, UDim2.fromOffset(10, 56))
		bar.ZIndex = 14
		set((st.xp - prevXp) / math.max(1, nextXp - prevXp))
	end
	Kit.Label({ Text = "ACHIEVEMENTS", Font = T.FontBold, TextSize = 12, Color = T.Accent2, Parent = sc, Order = 4, ZIndex = 13 })
	for i, a in ipairs(Achievements.List) do
		local got = p.achievements and p.achievements[a.id]
		local c = card(sc, 42, 4 + i)
		Kit.Label({
			Text = (got and "🏆 " or "○ ") .. a.name,
			Font = T.FontBold,
			TextSize = 13,
			Color = got and Color3.fromRGB(253, 224, 71) or T.Subtext,
			Size = UDim2.fromScale(0.4, 1),
			Position = UDim2.fromOffset(12, 0),
			Parent = c,
			ZIndex = 14,
		})
		Kit.Label({
			Text = a.desc .. (a.coins and ("  ·  ◆" .. a.coins) or ""),
			TextSize = 12,
			Color = T.Subtext,
			Size = UDim2.new(0.6, -20, 1, 0),
			Position = UDim2.fromScale(0.4, 0),
			Parent = c,
			ZIndex = 14,
		})
	end
end

----------------------------------------------------------------- inventory
function Menus.Inventory()
	local w = open("Parts Inventory (career benches)")
	local p = State.Profile
	local sc = Kit.Scroll({ Parent = w.body, Gap = 4, ZIndex = 13 })
	Kit.Label({
		Text = "Career benches use parts from here; removing a part returns it. Sandbox benches (Workshop, Collaboration Hall, Research Lab) are always free.",
		Wrap = true,
		AutoY = true,
		Size = UDim2.new(1, -8, 0, 0),
		Color = T.Subtext,
		Parent = sc,
		Order = 0,
		ZIndex = 13,
	})
	local order = 0
	for _, cat in ipairs(Registry.Categories) do
		order += 1
		Kit.Label({ Text = string.upper(cat.name), Font = T.FontBold, TextSize = 12, Color = T.Accent2, Parent = sc, Order = order, ZIndex = 13 })
		for _, def in ipairs(Registry.ByCategory(cat.id)) do
			order += 1
			local c = card(sc, 34, order)
			New(
				"Frame",
				{ Size = UDim2.fromOffset(12, 12), Position = UDim2.fromOffset(10, 11), BackgroundColor3 = def.color, Parent = c, ZIndex = 14 },
				{ Kit.Corner(6) }
			)
			Kit.Label({ Text = def.name, TextSize = 13, Size = UDim2.fromScale(0.5, 1), Position = UDim2.fromOffset(30, 0), Parent = c, ZIndex = 14 })
			Kit.Label({
				Text = "Tier " .. def.tier .. "  ·  ×" .. tostring(p and p.inventory[def.id] or 0),
				TextSize = 12,
				Color = T.Subtext,
				AlignX = Enum.TextXAlignment.Right,
				Size = UDim2.fromOffset(200, 34),
				Position = UDim2.new(1, -210, 0, 0),
				Parent = c,
				ZIndex = 14,
			})
		end
	end
	for key, n in pairs(p and p.inventory or {}) do
		if string.sub(key, 1, 4) == "pcb:" then
			order += 1
			local c = card(sc, 34, order)
			Kit.Label({
				Text = "Fabricated PCB: " .. string.sub(key, 5) .. "  ×" .. n,
				TextSize = 13,
				Size = UDim2.new(1, -20, 1, 0),
				Position = UDim2.fromOffset(12, 0),
				Parent = c,
				ZIndex = 14,
			})
		end
	end
end

----------------------------------------------------------------- shop
function Menus.Shop()
	local w = open("Parts Counter & Shop")
	local body = w.body
	local content = New("Frame", { Size = UDim2.new(1, 0, 1, -40), Position = UDim2.fromOffset(0, 40), BackgroundTransparency = 1, Parent = body, ZIndex = 13 })
	local function show(tab)
		for _, c in ipairs(content:GetChildren()) do
			c:Destroy()
		end
		local sc = Kit.Scroll({ Parent = content, Gap = 4, ZIndex = 13 })
		local p = State.Profile
		local items = {}
		for _, it in pairs(Shop.Items) do
			if
				(tab == "parts" and it.kind == "component")
				or (tab == "upgrades" and it.kind == "upgrade")
				or (tab == "cosmetics" and (it.kind == "cosmetic" or it.kind == "decor"))
			then
				table.insert(items, it)
			end
		end
		table.sort(items, function(a, b)
			return (a.tier or 0) == (b.tier or 0) and a.name < b.name or (a.tier or 0) < (b.tier or 0)
		end)
		if tab == "robux" then
			Kit.Label({
				Text = "Robux purchases are optional and never unlock engineering capability, missions, tiers or ranks.",
				Wrap = true,
				AutoY = true,
				Size = UDim2.new(1, -8, 0, 0),
				Color = T.Subtext,
				Parent = sc,
				Order = 0,
				ZIndex = 13,
			})
			local order = 0
			for _, gp in ipairs(Monet.GamePasses) do
				order += 1
				local c = card(sc, 52, order)
				Kit.Label({
					Text = gp.name .. ((p and p.passes and p.passes[gp.key]) and "  ✓ owned" or ""),
					Font = T.FontBold,
					TextSize = 14,
					Size = UDim2.new(1, -160, 0, 20),
					Position = UDim2.fromOffset(12, 6),
					Parent = c,
					ZIndex = 14,
				})
				Kit.Label({
					Text = gp.desc,
					TextSize = 12,
					Color = T.Subtext,
					Size = UDim2.new(1, -160, 0, 18),
					Position = UDim2.fromOffset(12, 28),
					Parent = c,
					ZIndex = 14,
					Truncate = true,
				})
				Kit.Button({
					Text = gp.id == 0 and "Coming soon" or "Get pass",
					Style = gp.id == 0 and "ghost" or "primary",
					Size = UDim2.fromOffset(120, 34),
					Position = UDim2.new(1, -132, 0, 9),
					Parent = c,
					ZIndex = 14,
					OnClick = function()
						local ok, err = Net.Request("Shop.PromptPass", gp.key)
						if not ok then State.Toast("info", gp.name, err) end
					end,
				})
			end
			for _, pr in ipairs(Monet.Products) do
				order += 1
				local c = card(sc, 52, order)
				Kit.Label({
					Text = pr.name,
					Font = T.FontBold,
					TextSize = 14,
					Size = UDim2.new(1, -160, 0, 20),
					Position = UDim2.fromOffset(12, 6),
					Parent = c,
					ZIndex = 14,
				})
				Kit.Label({
					Text = pr.desc,
					TextSize = 12,
					Color = T.Subtext,
					Size = UDim2.new(1, -160, 0, 18),
					Position = UDim2.fromOffset(12, 28),
					Parent = c,
					ZIndex = 14,
				})
				Kit.Button({
					Text = pr.id == 0 and "Coming soon" or "Buy",
					Style = pr.id == 0 and "ghost" or "primary",
					Size = UDim2.fromOffset(120, 34),
					Position = UDim2.new(1, -132, 0, 9),
					Parent = c,
					ZIndex = 14,
					OnClick = function()
						local ok, err = Net.Request("Shop.PromptProduct", pr.key)
						if not ok then State.Toast("info", pr.name, err) end
					end,
				})
			end
			return
		end
		for i, it in ipairs(items) do
			local c = card(sc, 44, i)
			local owned = p and ((p.upgrades and p.upgrades[it.id]) or (p.cosmetics and p.cosmetics[it.id]))
			local locked = it.kind == "component" and p and it.tier > p.tier
			Kit.Label({
				Text = it.name .. (it.qty and it.qty > 1 and (" ×" .. it.qty) or "") .. (owned and "  ✓" or ""),
				Font = T.FontBold,
				TextSize = 13,
				Size = UDim2.new(1, -240, 0, 18),
				Position = UDim2.fromOffset(12, 4),
				Parent = c,
				ZIndex = 14,
			})
			Kit.Label({
				Text = it.desc or (it.kind == "component" and ("Tier " .. it.tier .. " · you have " .. (p and p.inventory[it.component] or 0)) or ""),
				TextSize = 11,
				Color = T.Subtext,
				Size = UDim2.new(1, -240, 0, 16),
				Position = UDim2.fromOffset(12, 24),
				Parent = c,
				ZIndex = 14,
				Truncate = true,
			})
			local equipable = it.slot and owned
			Kit.Button({
				Text = locked and ("Tier " .. it.tier)
					or (equipable and ((p.equipped and p.equipped[it.slot] == it.id) and "Unequip" or "Equip") or ("◆ " .. it.price)),
				Style = locked and "ghost" or (equipable and "cyan" or "primary"),
				Size = UDim2.fromOffset(110, 32),
				Position = UDim2.new(1, -122, 0, 6),
				Parent = c,
				ZIndex = 14,
				OnClick = function()
					if locked then return end
					local ok, err
					if equipable then
						ok, err = Net.Request("Shop.Equip", it.id)
					else
						ok, err = Net.Request("Shop.Buy", it.id)
					end
					if not ok then
						State.Toast("error", it.name, err)
					else
						State.Toast("good", equipable and "Equipped" or "Purchased", it.name)
						task.delay(0.4, function()
							show(tab)
						end)
					end
				end,
			})
		end
	end
	local _, setActive = Kit.Tabs(body, { { "parts", "Components" }, { "upgrades", "Workshop" }, { "cosmetics", "Cosmetics" }, { "robux", "Premium" } }, show)
	setActive("parts")
	show("parts")
end

----------------------------------------------------------------- projects
function Menus.Projects()
	local w = open("Projects")
	local sc = Kit.Scroll({ Size = UDim2.new(0.6, -6, 1, 0), Parent = w.body, Gap = 6, ZIndex = 13 })
	local right = Kit.Scroll({ Size = UDim2.new(0.4, -6, 1, 0), Position = UDim2.new(0.6, 6, 0, 0), Parent = w.body, Gap = 6, ZIndex = 13 })
	local bench = State.OpenBench
	local function refresh()
		for _, c in ipairs(sc:GetChildren()) do
			if c:IsA("GuiObject") then c:Destroy() end
		end
		local ok, res = Net.Request("Project.List")
		if not ok then return end
		Kit.Label({
			Text = bench and ("Saving and loading uses the open bench: " .. bench.kind .. " in " .. (bench.state.lab or ""))
				or "Open a workstation first to save or load into it.",
			Color = bench and T.Subtext or T.Warn,
			Wrap = true,
			AutoY = true,
			Size = UDim2.new(1, -8, 0, 0),
			Parent = sc,
			Order = 0,
			ZIndex = 13,
		})
		for slot = 1, res.slots do
			local meta = res.projects[tostring(slot)]
			local c = card(sc, 52, slot)
			Kit.Label({
				Text = "Slot " .. slot .. ":  " .. (meta and meta.name or "empty"),
				Font = T.FontBold,
				TextSize = 13,
				Size = UDim2.new(1, -300, 0, 20),
				Position = UDim2.fromOffset(12, 6),
				Parent = c,
				ZIndex = 14,
			})
			Kit.Label({
				Text = meta and (meta.kind .. " · " .. os.date("%Y-%m-%d %H:%M", meta.t) .. " · " .. math.ceil(meta.size / 1024) .. " KB") or "",
				TextSize = 11,
				Color = T.Subtext,
				Size = UDim2.new(1, -300, 0, 16),
				Position = UDim2.fromOffset(12, 28),
				Parent = c,
				ZIndex = 14,
			})
			local row = New(
				"Frame",
				{ Size = UDim2.fromOffset(280, 34), Position = UDim2.new(1, -286, 0, 9), BackgroundTransparency = 1, Parent = c, ZIndex = 14 },
				{ Kit.List(Enum.FillDirection.Horizontal, 4) }
			)
			Kit.Button({
				Text = "Save",
				Size = UDim2.fromOffset(64, 32),
				Order = 1,
				Parent = row,
				ZIndex = 14,
				TextSize = 12,
				OnClick = function()
					if not bench then return end
					local nameBox
					local dlg = Kit.Window(screen, "Save project", UDim2.fromOffset(400, 180))
					nameBox = Kit.TextBox({
						Text = meta and meta.name or ("My " .. bench.kind .. " project"),
						Size = UDim2.new(1, 0, 0, 34),
						Parent = dlg.body,
						ZIndex = 13,
					})
					Kit.Button({
						Text = "Save",
						Size = UDim2.fromOffset(120, 34),
						Position = UDim2.new(1, -120, 1, -40),
						Parent = dlg.body,
						ZIndex = 13,
						OnClick = function()
							if bench.flush then bench.flush() end
							local okS, err = Net.Request("Project.Save", { slot = slot, name = nameBox.Text, bench = bench.id })
							dlg.close()
							if okS then
								State.Toast("good", "Saved", nameBox.Text)
								refresh()
							else
								State.Toast("error", "Save failed", err)
							end
						end,
					})
				end,
			})
			if meta then
				Kit.Button({
					Text = "Load",
					Size = UDim2.fromOffset(64, 32),
					Style = "cyan",
					Order = 2,
					Parent = row,
					ZIndex = 14,
					TextSize = 12,
					OnClick = function()
						if not bench then return end
						local okL, r = Net.Request("Project.Load", { slot = slot, bench = bench.id })
						if okL then
							State.Toast("good", "Loaded", meta.name .. ((r.problems and #r.problems > 0) and (" (" .. #r.problems .. " parts skipped)") or ""))
						else
							State.Toast("error", "Load failed", r)
						end
					end,
				})
				Kit.Button({
					Text = "Share",
					Size = UDim2.fromOffset(64, 32),
					Style = "ghost",
					Order = 3,
					Parent = row,
					ZIndex = 14,
					TextSize = 12,
					OnClick = function()
						if not bench then return end
						local okSh, r = Net.Request("Project.Share", { bench = bench.id, name = meta.name })
						if okSh then
							local dlg = Kit.Window(screen, "Shared!", UDim2.fromOffset(360, 170))
							Kit.Label({ Text = "Share code", Color = T.Subtext, Parent = dlg.body, ZIndex = 13 })
							local code = Kit.TextBox({
								Text = r.code,
								Size = UDim2.new(1, 0, 0, 44),
								Position = UDim2.fromOffset(0, 24),
								Parent = dlg.body,
								Mono = true,
								TextSize = 26,
								ZIndex = 13,
							})
							code.TextEditable = false
						else
							State.Toast("error", "Share failed", r)
						end
					end,
				})
				Kit.Button({
					Text = "✕",
					Size = UDim2.fromOffset(34, 32),
					Style = "danger",
					Order = 4,
					Parent = row,
					ZIndex = 14,
					TextSize = 12,
					OnClick = function()
						Kit.Confirm(screen, "Delete project?", "Slot " .. slot .. " (" .. meta.name .. ") will be deleted permanently.", function()
							Net.Request("Project.Delete", slot)
							refresh()
						end, "Delete")
					end,
				})
			end
		end
		for _, c in ipairs(right:GetChildren()) do
			if c:IsA("GuiObject") then c:Destroy() end
		end
		Kit.Label({ Text = "LOAD A SHARED PROJECT", Font = T.FontBold, TextSize = 12, Color = T.Accent2, Parent = right, Order = 0, ZIndex = 13 })
		local codeBox = Kit.TextBox({ Placeholder = "6-character code", Size = UDim2.new(1, -8, 0, 32), Parent = right, Order = 1, Mono = true, ZIndex = 13 })
		Kit.Button({
			Text = "Load into bench",
			Size = UDim2.new(1, -8, 0, 32),
			Style = "cyan",
			Order = 2,
			Parent = right,
			ZIndex = 13,
			OnClick = function()
				if not bench then
					State.Toast("warn", "Open a workstation first")
					return
				end
				local okL, r = Net.Request("Project.LoadShared", { code = codeBox.Text, bench = bench.id })
				if okL then
					State.Toast("good", "Loaded " .. r.name, "by " .. r.ownerName)
				else
					State.Toast("error", "Couldn't load", r)
				end
			end,
		})
		Kit.Label({ Text = "SHOWCASE (this server)", Font = T.FontBold, TextSize = 12, Color = T.Accent2, Parent = right, Order = 3, ZIndex = 13 })
		for i, sh in ipairs(res.showcase or {}) do
			local c = card(right, 44, 3 + i)
			Kit.Label({
				Text = sh.name,
				Font = T.FontBold,
				TextSize = 13,
				Size = UDim2.new(1, -80, 0, 18),
				Position = UDim2.fromOffset(10, 4),
				Parent = c,
				ZIndex = 14,
				Truncate = true,
			})
			Kit.Label({
				Text = sh.ownerName .. " · " .. sh.kind,
				TextSize = 11,
				Color = T.Subtext,
				Size = UDim2.new(1, -80, 0, 16),
				Position = UDim2.fromOffset(10, 24),
				Parent = c,
				ZIndex = 14,
			})
			Kit.Label({
				Text = sh.code,
				Font = T.Mono,
				TextSize = 14,
				Color = T.Accent2,
				AlignX = Enum.TextXAlignment.Right,
				Size = UDim2.fromOffset(70, 44),
				Position = UDim2.new(1, -78, 0, 0),
				Parent = c,
				ZIndex = 14,
			})
		end
	end
	refresh()
end

----------------------------------------------------------------- multiplayer / social
function Menus.Social()
	local w = open("Collaboration & Community")
	local left = Kit.Scroll({ Size = UDim2.new(0.5, -6, 1, 0), Parent = w.body, Gap = 6, ZIndex = 13 })
	local right = Kit.Scroll({ Size = UDim2.new(0.5, -6, 1, 0), Position = UDim2.new(0.5, 6, 0, 0), Parent = w.body, Gap = 6, ZIndex = 13 })
	local bench = State.OpenBench
	Kit.Label({ Text = "ENGINEERS IN THIS SERVER", Font = T.FontBold, TextSize = 12, Color = T.Accent2, Parent = left, Order = 0, ZIndex = 13 })
	Kit.Label({
		Text = bench and bench.role == "owner" and "Invite someone to edit your open bench, or visit their workshop plot in the Collaboration Hall."
			or "Open your own bench to invite collaborators. Walk up to anyone's bench to watch it live.",
		Wrap = true,
		AutoY = true,
		Size = UDim2.new(1, -8, 0, 0),
		Color = T.Subtext,
		Parent = left,
		Order = 1,
		ZIndex = 13,
	})
	for i, plr in ipairs(Players:GetPlayers()) do
		if plr ~= Players.LocalPlayer then
			local c = card(left, 46, 1 + i)
			Kit.Label({
				Text = plr.DisplayName,
				Font = T.FontBold,
				TextSize = 13,
				Size = UDim2.new(1, -120, 0, 18),
				Position = UDim2.fromOffset(12, 4),
				Parent = c,
				ZIndex = 14,
			})
			Kit.Label({
				Text = tostring(plr:GetAttribute("CVRank") or "") .. (plr:GetAttribute("CVPlot") and ("  ·  Workshop " .. plr:GetAttribute("CVPlot")) or ""),
				TextSize = 11,
				Color = T.Subtext,
				Size = UDim2.new(1, -120, 0, 16),
				Position = UDim2.fromOffset(12, 24),
				Parent = c,
				ZIndex = 14,
			})
			if bench and bench.role == "owner" then
				Kit.Button({
					Text = "Invite",
					Size = UDim2.fromOffset(90, 30),
					Position = UDim2.new(1, -100, 0, 8),
					Parent = c,
					ZIndex = 14,
					TextSize = 12,
					OnClick = function()
						local ok, err = Net.Request("Bench.Invite", { bench = bench.id, userId = plr.UserId })
						State.Toast(ok and "good" or "error", ok and ("Invited " .. plr.DisplayName) or "Invite failed", err)
					end,
				})
			end
		end
	end
	if #Players:GetPlayers() <= 1 then
		Kit.Label({ Text = "You're the only engineer here right now.", Color = T.Subtext, Parent = left, Order = 50, ZIndex = 13 })
	end
	task.spawn(function()
		local ok, res = Net.Request("Social.Leaderboard")
		if not ok then return end
		local c = card(right, 120, 0)
		Kit.Label({
			Text = "WEEKLY ENGINEERING CHALLENGE",
			Font = T.FontBold,
			TextSize = 12,
			Color = T.Accent2,
			Size = UDim2.new(1, -16, 0, 18),
			Position = UDim2.fromOffset(10, 6),
			Parent = c,
			ZIndex = 14,
		})
		Kit.Label({
			Text = res.challenge.title,
			Font = T.FontBold,
			TextSize = 14,
			Size = UDim2.new(1, -16, 0, 18),
			Position = UDim2.fromOffset(10, 26),
			Parent = c,
			ZIndex = 14,
		})
		Kit.Label({
			Text = res.challenge.brief .. " (" .. STATION_NAMES[res.challenge.station] .. ")",
			TextSize = 12,
			Color = T.Subtext,
			Wrap = true,
			Size = UDim2.new(1, -16, 0, 34),
			Position = UDim2.fromOffset(10, 46),
			Parent = c,
			ZIndex = 14,
		})
		Kit.Button({
			Text = "Start timer",
			Size = UDim2.fromOffset(110, 28),
			Position = UDim2.fromOffset(10, 84),
			Style = "cyan",
			Parent = c,
			ZIndex = 14,
			TextSize = 12,
			OnClick = function()
				Net.Request("Challenge.Start")
				State.Toast("info", "Challenge started", "Build it, then press Submit challenge.")
			end,
		})
		Kit.Button({
			Text = "Submit challenge",
			Size = UDim2.fromOffset(130, 28),
			Position = UDim2.fromOffset(126, 84),
			Parent = c,
			ZIndex = 14,
			TextSize = 12,
			OnClick = function()
				local b = State.OpenBench
				if not b then
					State.Toast("warn", "Open the matching workstation first")
					return
				end
				local okS, r = Net.Request("Challenge.Submit", b.id)
				if not okS then
					State.Toast("error", "Challenge", r)
					return
				end
				if r.passed then
					State.Toast("achievement", "Challenge complete!", string.format("%.1f s", r.seconds))
				else
					State.Toast("warn", "Not yet", r.results[1] and r.results[1].text)
				end
			end,
		})
		local board = res.boards.challenge or {}
		Kit.Label({ Text = "FASTEST THIS WEEK", Font = T.FontBold, TextSize = 12, Color = T.Accent2, Parent = right, Order = 1, ZIndex = 13 })
		for i, e in ipairs(board) do
			Kit.Label({ Text = i .. ". " .. e.name .. "  " .. e.seconds .. " s", TextSize = 13, Parent = right, Order = 1 + i, ZIndex = 13 })
		end
		if #board == 0 then Kit.Label({ Text = "No times yet. Be the first!", Color = T.Subtext, Parent = right, Order = 2, ZIndex = 13 }) end
		Kit.Label({ Text = "TOP ENGINEERS (XP)", Font = T.FontBold, TextSize = 12, Color = T.Accent2, Parent = right, Order = 20, ZIndex = 13 })
		for i, e in ipairs(res.boards.xp or {}) do
			Kit.Label({ Text = i .. ". " .. e.name .. " · " .. e.rank .. " · " .. e.xp .. " XP", TextSize = 13, Parent = right, Order = 20 + i, ZIndex = 13 })
		end
		if #(res.boards.xp or {}) == 0 then
			Kit.Label({ Text = "Leaderboards need DataStores (live servers).", Color = T.Subtext, Parent = right, Order = 21, ZIndex = 13 })
		end
	end)
end

----------------------------------------------------------------- learning paths
Menus.LearnPaths = {
	{
		"Workshop navigation",
		"Walk with WASD, press E at any glowing workstation. Sandbox benches (purple screens) have every part for free. Tier doors open as your rank grows.",
	},
	{ "Components", "Open the Parts list (left dock) to see what each component does. Hover a part in the catalog for its description." },
	{
		"Breadboard placement",
		"Pick a part, then click a hole. Holes a–e in a column are joined, f–j are joined, and the long red/blue rails run along the edges. Press R to rotate.",
	},
	{
		"Wires",
		"Choose the Wire tool, pick a colour, click the start point, then the end point. Wires can go to holes, the PSU, the function generator or board pins.",
	},
	{ "Basic circuits", "Power → resistor → LED anode → LED cathode → ground. Hover any hole to see everything connected to it and its voltage." },
	{ "Multimeter", "Probe tool: choose V, A, Ω or continuity, click the red point, then the black point. Measure resistance with the PSU off." },
	{ "Soldering", "At a soldering station, place parts, hold the mouse on a pad, tap F to feed solder, release in the green window. Inspect, rework, test." },
	{ "Microcontroller programming", "At an embedded station, open the Code tab, write setup() and loop(), press Upload & Run. Serial output appears below." },
	{ "Sensors", "Sensors are real circuit elements: change light, temperature or distance in the inspector and watch analogRead follow." },
	{ "Digital logic", "In the Digital Lab, drop gates, connect output ports to input ports, toggle inputs and open the truth table." },
	{ "PCB design", "Pick a template in the PCB terminal, place footprints, route traces, pass DRC and manufacture. Then solder it!" },
	{ "FPGA programming", "Write a VeriLite module `top` in the FPGA lab, Verify, Simulate to see waveforms, then Upload & Run and play with switches." },
}
function Menus.Learn()
	local w = open("Learning Paths")
	local sc = Kit.Scroll({ Parent = w.body, Gap = 6, ZIndex = 13 })
	Kit.Label({
		Text = "Tutorials are optional: dip into any topic, in any order. Professor Iris Kade in the reception also explains each lab.",
		Wrap = true,
		AutoY = true,
		Size = UDim2.new(1, -8, 0, 0),
		Color = T.Subtext,
		Parent = sc,
		Order = 0,
		ZIndex = 13,
	})
	for i, step in ipairs(Menus.LearnPaths) do
		local c = card(sc, 70, i)
		Kit.Label({
			Text = i .. ". " .. step[1],
			Font = T.FontBold,
			TextSize = 14,
			Size = UDim2.new(1, -20, 0, 20),
			Position = UDim2.fromOffset(12, 6),
			Parent = c,
			ZIndex = 14,
		})
		Kit.Label({
			Text = step[2],
			TextSize = 12,
			Color = T.Subtext,
			Wrap = true,
			Size = UDim2.new(1, -24, 0, 38),
			Position = UDim2.fromOffset(12, 28),
			Parent = c,
			ZIndex = 14,
		})
	end
end

----------------------------------------------------------------- settings
function Menus.Settings()
	local w = open("Settings", UDim2.fromOffset(520, 460))
	local p = State.Profile
	local s = p and table.clone(p.settings) or {}
	local sc = Kit.Scroll({ Parent = w.body, Gap = 8, ZIndex = 13 })
	local function slider(key, label, order)
		local c = card(sc, 50, order)
		Kit.Label({ Text = label, TextSize = 13, Size = UDim2.fromScale(0.5, 1), Position = UDim2.fromOffset(12, 0), Parent = c, ZIndex = 14 })
		local val = Kit.Label({
			Text = string.format("%d%%", (s[key] or 0) * 100),
			Font = T.Mono,
			AlignX = Enum.TextXAlignment.Right,
			Size = UDim2.fromOffset(60, 50),
			Position = UDim2.new(1, -170, 0, 0),
			Parent = c,
			ZIndex = 14,
		})
		local function set(v)
			s[key] = math.clamp(math.floor(v * 10 + 0.5) / 10, 0, 1)
			val.Text = string.format("%d%%", s[key] * 100)
			Net.Request("Settings.Set", { [key] = s[key] })
			if Menus.OnSettings then Menus.OnSettings(s) end
		end
		Kit.Button({
			Text = "−",
			Size = UDim2.fromOffset(40, 32),
			Position = UDim2.new(1, -100, 0, 9),
			Style = "ghost",
			Parent = c,
			ZIndex = 14,
			OnClick = function()
				set((s[key] or 0) - 0.1)
			end,
		})
		Kit.Button({
			Text = "+",
			Size = UDim2.fromOffset(40, 32),
			Position = UDim2.new(1, -54, 0, 9),
			Style = "ghost",
			Parent = c,
			ZIndex = 14,
			OnClick = function()
				set((s[key] or 0) + 0.1)
			end,
		})
	end
	slider("music", "Music volume", 1)
	slider("sfx", "Sound effects", 2)
	slider("env", "Lab ambience", 3)
	local c = card(sc, 60, 4)
	Kit.Label({
		Text = "Soldering assist mode\nWider timing windows (accessibility).",
		TextSize = 13,
		Wrap = true,
		Size = UDim2.new(1, -150, 1, 0),
		Position = UDim2.fromOffset(12, 0),
		Parent = c,
		ZIndex = 14,
	})
	local t = Kit.Button({
		Text = s.assist and "ON" or "OFF",
		Size = UDim2.fromOffset(90, 32),
		Position = UDim2.new(1, -100, 0, 14),
		Style = s.assist and "good" or "ghost",
		Parent = c,
		ZIndex = 14,
	})
	t.Activated:Connect(function()
		s.assist = not s.assist
		t.Text = s.assist and "ON" or "OFF"
		Net.Request("Settings.Set", { assist = s.assist })
	end)
	Kit.Label({
		Text = "CircuitVerse v" .. Config.Version .. " · simulation is simplified for real-time play; see the in-game docs.",
		TextSize = 11,
		Color = T.Subtext,
		Wrap = true,
		AutoY = true,
		Size = UDim2.new(1, -8, 0, 0),
		Parent = sc,
		Order = 10,
		ZIndex = 13,
	})
end

function Menus.Init(gui: ScreenGui)
	screen = gui
end

function Menus.Open(id: string)
	local map = {
		missions = Menus.Missions,
		career = Menus.Career,
		inventory = Menus.Inventory,
		shop = Menus.Shop,
		projects = Menus.Projects,
		multiplayer = Menus.Social,
		learn = Menus.Learn,
		settings = Menus.Settings,
	}
	if map[id] then map[id]() end
end

function Menus.CloseAll()
	if current then current.close() end
end

return Menus
