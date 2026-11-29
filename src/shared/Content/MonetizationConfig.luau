-- CircuitVerse monetization configuration.
--
-- IMPORTANT: every id below is 0 (= not configured). Real ids must be created in the Creator
-- Dashboard (or with Open Cloud) and pasted here. While an id is 0 the shop shows the item as
-- "coming soon" and the server refuses to prompt or grant it. See MONETIZATION.md.
--
-- Design rules: Robux never buys engineering capability, missions, tiers or ranks. Gamepasses give
-- space, cosmetics and convenience; developer products give coins (which only buy parts for career
-- benches, cosmetics and decorations; sandbox benches are free).
local M = {}

M.GamePasses = {
	{
		key = "premium_workshop",
		id = 0,
		name = "Premium Workshop",
		desc = "A larger personal workshop with extra decoration space and a second sandbox bench.",
	},
	{ key = "extra_slots", id = 0, name = "Extra Project Slots", desc = "Project storage grows from 6 to 24 slots." },
	{ key = "vip_lounge", id = 0, name = "VIP Engineering Lounge", desc = "Access to the rooftop lounge and its cosmetic props." },
	{ key = "workshop_themes", id = 0, name = "Custom Workshop Themes", desc = "Walnut, Cleanroom and Retro workshop themes." },
	{ key = "tool_skins", id = 0, name = "Cosmetic Tool Pack", desc = "Alternative finishes for the iron, multimeter and scope." },
	{ key = "ui_themes", id = 0, name = "Premium UI Themes", desc = "Additional interface colour themes." },
	{ key = "showcase_plus", id = 0, name = "Showcase Expansion", desc = "Three extra pedestals for shared projects in the showcase hall." },
}

M.Products = {
	{ key = "coins_small", id = 0, name = "Coin Pouch", coins = 500, desc = "500 coins." },
	{ key = "coins_medium", id = 0, name = "Coin Crate", coins = 1500, desc = "1,500 coins." },
	{ key = "coins_large", id = 0, name = "Coin Vault", coins = 4000, desc = "4,000 coins." },
	{
		key = "cosmetic_pack",
		id = 0,
		name = "Workshop Cosmetic Pack",
		cosmetics = { "cos:plant", "cos:poster_ohm", "cos:neon_sign" },
		desc = "Three decorations.",
	},
	{ key = "limited_pack", id = 0, name = "Founders Cosmetic Pack", cosmetics = { "cos:iron_gold", "cos:wire_neon" }, desc = "Gold iron + neon wires." },
	{ key = "event_pack", id = 0, name = "Event Cosmetic Pack", cosmetics = { "cos:trophy" }, desc = "Seasonal trophy shelf." },
}

function M.PassByKey(key: string)
	for _, p in ipairs(M.GamePasses) do
		if p.key == key then return p end
	end
	return nil
end

function M.ProductById(id: number)
	if id == 0 then return nil end
	for _, p in ipairs(M.Products) do
		if p.id == id then return p end
	end
	return nil
end

function M.ProductByKey(key: string)
	for _, p in ipairs(M.Products) do
		if p.key == key then return p end
	end
	return nil
end

return M
